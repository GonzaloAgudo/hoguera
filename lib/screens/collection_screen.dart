import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/firebase.dart';
import '../services/firestore_value.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'firestore_screens.dart';

// ============================================================ Campos detectados

/// Lo que sabemos de un campo a partir de los documentos cargados.
class FieldInfo {
  FieldInfo(this.path, this.type);
  final String path;
  FsType type;
  int seen = 0;

  /// Valores distintos vistos (texto para mostrar → valor tipado) y cuántas veces.
  final Map<String, Map<String, dynamic>> values = {};
  final Map<String, int> counts = {};

  List<MapEntry<String, Map<String, dynamic>>> get topValues {
    final keys = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return keys.take(14).map((k) => MapEntry(k, values[k]!)).toList();
  }
}

String valueLabel(Map<String, dynamic> v) {
  final t = typeOf(v);
  if (t == FsType.timestamp) return fmtDate(parseIso(v['timestampValue']));
  if (t == FsType.boolean) return v['booleanValue'] == true ? 'sí' : 'no';
  if (t == FsType.reference) return '${v['referenceValue']}'.split('/documents/').last;
  return editText(v);
}

/// Analiza los documentos y devuelve sus campos (incluye un nivel de mapas: a.b).
Map<String, FieldInfo> inferFields(List<Map<String, dynamic>> docs) {
  final out = <String, FieldInfo>{};
  void add(String path, Map<String, dynamic> v) {
    final t = typeOf(v);
    final info = out.putIfAbsent(path, () => FieldInfo(path, t));
    info.seen++;
    if (info.type == FsType.nulo) info.type = t;
    if (t == FsType.array) {
      for (final e in ((v['arrayValue']?['values'] as List?) ?? []).take(20)) {
        final m = (e as Map).cast<String, dynamic>();
        if (typeOf(m) == FsType.map || typeOf(m) == FsType.array) continue;
        final k = valueLabel(m);
        if (k.length > 60) continue;
        info.values[k] = m;
        info.counts[k] = (info.counts[k] ?? 0) + 1;
      }
      return;
    }
    if (t == FsType.map || t == FsType.bytes) return;
    final k = valueLabel(v);
    if (k.isEmpty || k.length > 60) return;
    info.values[k] = v;
    info.counts[k] = (info.counts[k] ?? 0) + 1;
  }

  for (final d in docs) {
    final fields = (d['fields'] as Map?)?.cast<String, dynamic>() ?? {};
    for (final e in fields.entries) {
      final v = (e.value as Map).cast<String, dynamic>();
      add(e.key, v);
      if (typeOf(v) == FsType.map) {
        final sub = (v['mapValue']?['fields'] as Map?)?.cast<String, dynamic>() ?? {};
        for (final s in sub.entries) {
          add('${e.key}.${s.key}', (s.value as Map).cast<String, dynamic>());
        }
      }
    }
  }
  return out;
}

IconData typeIcon(FsType t) => switch (t) {
      FsType.string => Icons.text_fields_rounded,
      FsType.integer || FsType.double => Icons.tag_rounded,
      FsType.boolean => Icons.toggle_on_outlined,
      FsType.timestamp => Icons.event_rounded,
      FsType.array => Icons.data_array_rounded,
      FsType.map => Icons.data_object_rounded,
      FsType.reference => Icons.link_rounded,
      FsType.geopoint => Icons.place_outlined,
      _ => Icons.help_outline_rounded,
    };

Color typeColor(FsType t) => switch (t) {
      FsType.string => const Color(0xFF9BE15D),
      FsType.integer || FsType.double => const Color(0xFF5B9DFF),
      FsType.boolean => const Color(0xFFFF6FA8),
      FsType.timestamp => C.flame,
      FsType.reference => const Color(0xFF2DD4BF),
      _ => C.muted,
    };

// ============================================================ Condiciones

class Cond {
  Cond(this.field, this.op, this.value, {this.type = FsType.string});
  final String field;
  final String op;
  final Map<String, dynamic>? value;
  final FsType type;

  QFilter get filter => QFilter(field, op, value);

  String get label {
    final v = value == null ? '' : ' ${valueLabel(value!)}';
    return '$field ${opLabel(op, type)}$v';
  }
}

String opLabel(String op, FsType t) {
  final date = t == FsType.timestamp;
  return switch (op) {
    'EQUAL' => 'es',
    'NOT_EQUAL' => 'no es',
    'GREATER_THAN' => date ? 'después de' : 'mayor que',
    'GREATER_THAN_OR_EQUAL' => date ? 'desde' : 'mayor o igual que',
    'LESS_THAN' => date ? 'antes de' : 'menor que',
    'LESS_THAN_OR_EQUAL' => date ? 'hasta' : 'menor o igual que',
    'ARRAY_CONTAINS' => 'contiene',
    'IS_NULL' => 'está vacío (null)',
    'IS_NOT_NULL' => 'tiene valor',
    _ => op,
  };
}

List<String> opsFor(FsType t) => switch (t) {
      FsType.boolean => ['EQUAL'],
      FsType.array => ['ARRAY_CONTAINS'],
      FsType.integer || FsType.double || FsType.timestamp => [
          'EQUAL',
          'GREATER_THAN',
          'GREATER_THAN_OR_EQUAL',
          'LESS_THAN',
          'LESS_THAN_OR_EQUAL',
          'NOT_EQUAL',
        ],
      _ => ['EQUAL', 'NOT_EQUAL', 'IS_NULL', 'IS_NOT_NULL'],
    };

// ============================================================ Pantalla de colección

class CollectionScreen extends StatefulWidget {
  const CollectionScreen({
    super.key,
    required this.project,
    required this.db,
    required this.path,
    this.initialConds = const [],
  });
  final String project;
  final String db;
  final String path;
  final List<Cond> initialConds;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  final List<Map<String, dynamic>> _docs = [];
  final List<Map<String, dynamic>> _sample = [];
  Map<String, FieldInfo> _fields = {};
  String? _next;
  bool _loading = true;
  Object? _error;
  int? _count;
  late final List<Cond> _conds = List.of(widget.initialConds);
  String? _orderBy;
  bool _desc = true;

  final _search = TextEditingController();
  String _live = '';
  String? _searched; // texto buscado en toda la colección
  List<String> _searchedFields = [];

  String get p => widget.project;
  bool get _filtered => _conds.isNotEmpty || _orderBy != null;

  @override
  void initState() {
    super.initState();
    countDocuments(p, widget.db, widget.path)
        .then((c) => mounted ? setState(() => _count = c) : null)
        .catchError((_) => null);
    if (_filtered) _loadSample();
    _reload();
  }

  Future<void> _loadSample() async {
    try {
      final page = await listDocuments(p, widget.db, widget.path, pageSize: 60);
      _addSample(page.docs);
    } catch (_) {}
  }

  void _addSample(List<Map<String, dynamic>> docs) {
    final known = _sample.map((d) => d['name']).toSet();
    _sample.addAll(docs.where((d) => !known.contains(d['name'])));
    if (mounted) setState(() => _fields = inferFields(_sample));
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
      _docs.clear();
      _next = null;
      _searched = null;
    });
    try {
      if (_filtered) {
        _docs.addAll(await runQuery(p, widget.db, widget.path,
            filters: _conds.map((c) => c.filter).toList(), orderBy: _orderBy, desc: _desc, limit: 200));
      } else {
        final page = await listDocuments(p, widget.db, widget.path, pageSize: 40);
        _docs.addAll(page.docs);
        _next = page.next;
        _addSample(page.docs);
      }
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _more() async {
    setState(() => _loading = true);
    try {
      final page = await listDocuments(p, widget.db, widget.path, pageToken: _next, pageSize: 40);
      _docs.addAll(page.docs);
      _next = page.next;
      _addSample(page.docs);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Busca el texto exacto en todos los campos de texto/número conocidos.
  Future<void> _searchAll() async {
    final q = _search.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (_sample.isEmpty) await _loadSample();
    final num? n = num.tryParse(q);
    final targets = <(String, Map<String, dynamic>, String)>[];
    for (final f in _fields.values) {
      if (f.type == FsType.string) {
        targets.add((f.path, {'stringValue': q}, 'EQUAL'));
      } else if (n != null && (f.type == FsType.integer || f.type == FsType.double)) {
        targets.add((f.path, n is int ? {'integerValue': '$n'} : {'doubleValue': n}, 'EQUAL'));
      } else if (f.type == FsType.array) {
        targets.add((f.path, {'stringValue': q}, 'ARRAY_CONTAINS'));
      }
    }
    setState(() {
      _loading = true;
      _error = null;
      _docs.clear();
      _next = null;
    });
    final found = <String, Map<String, dynamic>>{};
    final hitFields = <String>{};
    // El propio ID del documento
    try {
      final d = await getDocument(p, widget.db, '${widget.path}/$q');
      found[d['name']] = d;
      hitFields.add('ID');
    } catch (_) {}
    await Future.wait(targets.take(25).map((t) async {
      try {
        final r = await runQuery(p, widget.db, widget.path,
            filters: [..._conds.map((c) => c.filter), QFilter(t.$1, t.$3, t.$2)], limit: 200);
        if (r.isNotEmpty) hitFields.add(t.$1);
        for (final d in r) {
          found[d['name']] = d;
        }
      } catch (_) {}
    }));
    if (!mounted) return;
    setState(() {
      _docs.addAll(found.values);
      _searched = q;
      _searchedFields = hitFields.toList()..sort();
      _loading = false;
    });
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _live = '');
    if (_searched != null) _reload();
  }

  Future<void> _addCond([Cond? editing]) async {
    if (_sample.isEmpty) await _loadSample();
    if (!mounted) return;
    final r = await showModalBottomSheet<Cond>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CondBuilder(fields: _fields.values.toList(), initial: editing),
    );
    if (r == null) return;
    setState(() {
      if (editing != null) _conds.remove(editing);
      _conds.add(r);
    });
    _reload();
  }

  Future<void> _pickOrder() async {
    if (_sample.isEmpty) await _loadSample();
    if (!mounted) return;
    final sortable = _fields.values.where((f) => f.type != FsType.map && f.type != FsType.array).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Ordenar por', style: display(22, weight: FontWeight.w600)),
            ),
            if (_orderBy != null)
              ListTile(
                leading: const Icon(Icons.close_rounded),
                title: const Text('Sin orden'),
                onTap: () => Navigator.pop(ctx, ''),
              ),
            for (final f in sortable)
              ListTile(
                leading: Icon(typeIcon(f.type), color: typeColor(f.type)),
                title: Text(f.path),
                trailing: _orderBy == f.path ? const Icon(Icons.check_rounded, color: C.ember) : null,
                onTap: () => Navigator.pop(ctx, f.path),
              ),
          ]),
        ),
      ),
    );
    if (r == null) return;
    setState(() => _orderBy = r.isEmpty ? null : r);
    _reload();
  }

  Future<void> _add() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => DocEditor(project: p, db: widget.db, collectionPath: widget.path)),
    );
    if (saved == true) _reload();
  }

  bool _liveMatch(Map<String, dynamic> d) {
    if (_live.isEmpty) return true;
    final id = relPath(d['name']).split('/').last.toLowerCase();
    if (id.contains(_live)) return true;
    final fields = (d['fields'] as Map?)?.cast<String, dynamic>() ?? {};
    return fields.values.any((v) => preview((v as Map).cast<String, dynamic>(), max: 400).toLowerCase().contains(_live));
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.path.split('/').last;
    final shown = _docs.where(_liveMatch).toList();
    return Scaffold(
      appBar: AppBar(
        title: SvcTitle(Svc.firestore, title: name, subtitle: _count == null ? widget.path : '${widget.path} · $_count docs'),
      ),
      floatingActionButton: FloatingActionButton(tooltip: 'Nuevo documento', onPressed: _add, child: const Icon(Icons.add_rounded)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => _live = v.trim().toLowerCase()),
            onSubmitted: (_) => _searchAll(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded, color: C.muted),
              hintText: 'Buscar: email, ID de usuario, nombre…',
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.close_rounded), onPressed: _clearSearch),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              ActionChip(
                avatar: const Icon(Icons.tune_rounded, size: 18, color: C.flame),
                label: const Text('Filtrar'),
                onPressed: () => _addCond(),
              ),
              const SizedBox(width: 8),
              for (final c in _conds) ...[
                InputChip(
                  label: Text(c.label),
                  backgroundColor: Svc.firestore.color.withValues(alpha: 0.14),
                  side: BorderSide(color: Svc.firestore.color.withValues(alpha: 0.35)),
                  onPressed: () => _addCond(c),
                  onDeleted: () {
                    setState(() => _conds.remove(c));
                    _reload();
                  },
                ),
                const SizedBox(width: 8),
              ],
              ActionChip(
                avatar: Icon(_orderBy == null ? Icons.swap_vert_rounded : (_desc ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded),
                    size: 18, color: _orderBy == null ? C.muted : C.flame),
                label: Text(_orderBy == null ? 'Ordenar' : _orderBy!),
                onPressed: _pickOrder,
              ),
              if (_orderBy != null) ...[
                const SizedBox(width: 8),
                ActionChip(
                  label: Text(_desc ? 'Mayor primero' : 'Menor primero'),
                  onPressed: () {
                    setState(() => _desc = !_desc);
                    _reload();
                  },
                ),
              ],
            ],
          ),
        ),
        if (_live.isNotEmpty && _searched == null && !_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Panel(
              margin: EdgeInsets.zero,
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(children: [
                Expanded(
                  child: Text('${shown.length} coincidencias en los ${_docs.length} cargados',
                      style: const TextStyle(color: C.muted, fontSize: 13)),
                ),
                TextButton.icon(
                  onPressed: _searchAll,
                  icon: const Icon(Icons.travel_explore_rounded, size: 18),
                  label: const Text('Buscar en todo'),
                ),
              ]),
            ),
          ),
        if (_searched != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Panel(
              margin: EdgeInsets.zero,
              color: C.ember.withValues(alpha: 0.08),
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              child: Row(children: [
                const Icon(Icons.travel_explore_rounded, color: C.flame, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _docs.isEmpty
                        ? 'Nada con «$_searched» exacto en ningún campo.'
                        : '${_docs.length} documentos con «$_searched» en: ${_searchedFields.join(', ')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: _clearSearch),
              ]),
            ),
          ),
        const SizedBox(height: 4),
        Expanded(child: _body(shown)),
      ]),
    );
  }

  Widget _body(List<Map<String, dynamic>> shown) {
    if (_error != null) return _QueryError(error: _error!, onRetry: _reload);
    if (_loading && _docs.isEmpty) return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    if (shown.isEmpty) {
      return RefreshIndicator(
        onRefresh: _reload,
        child: EmptyView(_filtered || _live.isNotEmpty ? 'Ningún documento cumple el filtro.' : 'Sin documentos.',
            icon: Icons.search_off_rounded),
      );
    }
    final showMore = _next != null && _live.isEmpty && _searched == null;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: shown.length + (showMore ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == shown.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                  : OutlinedButton(onPressed: _more, child: const Text('Cargar más')),
            );
          }
          return DocCard(
            doc: shown[i],
            highlight: _conds.map((c) => c.field).toSet()..addAll(_orderBy == null ? [] : [_orderBy!]),
            onTap: () async {
              final changed = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                    builder: (_) => DocumentScreen(project: p, db: widget.db, path: relPath(shown[i]['name']))),
              );
              if (changed == true) _reload();
            },
          );
        },
      ),
    );
  }
}

/// Tarjeta de documento: ID + algunos campos, priorizando los filtrados.
class DocCard extends StatelessWidget {
  const DocCard({super.key, required this.doc, required this.onTap, this.highlight = const {}, this.note});
  final Map<String, dynamic> doc;
  final VoidCallback onTap;
  final Set<String> highlight;
  final String? note;

  dynamic _get(Map<String, dynamic> fields, String path) {
    final parts = path.split('.');
    dynamic cur = fields[parts.first];
    for (final s in parts.skip(1)) {
      cur = (cur as Map?)?['mapValue']?['fields']?[s];
    }
    return cur;
  }

  @override
  Widget build(BuildContext context) {
    final rel = relPath(doc['name']);
    final id = rel.split('/').last;
    final fields = (doc['fields'] as Map?)?.cast<String, dynamic>() ?? {};
    final missing = doc['fields'] == null && doc['createTime'] == null;
    final keys = <String>[
      ...highlight.where((h) => _get(fields, h) != null),
      ...(fields.keys.toList()..sort()).where((k) => !highlight.contains(k)),
    ].take(4).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.description_rounded, size: 16, color: Svc.firestore.color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(id,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 13.5)),
                ),
                if (note != null) Pill(note!, color: Svc.firestore.color),
              ]),
              if (missing)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Solo contiene subcolecciones', style: TextStyle(color: C.muted, fontSize: 12.5)),
                ),
              for (final k in keys)
                () {
                  final v = (_get(fields, k) as Map).cast<String, dynamic>();
                  final t = typeOf(v);
                  final hl = highlight.contains(k);
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(
                        width: 112,
                        child: Text(k,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: hl ? Svc.firestore.color : C.muted,
                                fontSize: 12.5,
                                fontWeight: hl ? FontWeight.w700 : FontWeight.w400)),
                      ),
                      Expanded(
                        child: Text(
                          t == FsType.timestamp ? valueLabel(v) : preview(v, max: 60),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: typeColor(t) == C.muted ? C.text : typeColor(t)),
                        ),
                      ),
                    ]),
                  );
                }(),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Error de consulta; si Firestore pide un índice, ofrece crearlo.
class _QueryError extends StatelessWidget {
  const _QueryError({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = error.toString();
    final url = RegExp(r'https://console\.firebase\.google\.com\S+').firstMatch(s)?.group(0);
    if (url == null || !s.toLowerCase().contains('index')) return ErrorView(error: error, onRetry: onRetry);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: C.flame.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(24)),
            child: const Icon(Icons.bolt_rounded, size: 38, color: C.flame),
          ),
          const SizedBox(height: 18),
          Text('Hace falta un índice', style: display(22, weight: FontWeight.w600)),
          const SizedBox(height: 10),
          const Text(
            'Firestore necesita un índice para combinar estos filtros u orden. Créalo con un toque (tarda 1-2 minutos) y vuelve a intentarlo.',
            textAlign: TextAlign.center,
            style: TextStyle(color: C.muted, height: 1.4),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Crear índice'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ]),
      ),
    );
  }
}

// ============================================================ Constructor de filtros

class _CondBuilder extends StatefulWidget {
  const _CondBuilder({required this.fields, this.initial});
  final List<FieldInfo> fields;
  final Cond? initial;

  @override
  State<_CondBuilder> createState() => _CondBuilderState();
}

class _CondBuilderState extends State<_CondBuilder> {
  FieldInfo? _field;
  late String _op;
  final _value = TextEditingController();
  final _custom = TextEditingController();
  bool _customField = false;
  DateTime? _date;
  String _fieldQuery = '';

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    if (init != null) {
      _field = widget.fields.where((f) => f.path == init.field).firstOrNull ?? FieldInfo(init.field, init.type);
      _op = init.op;
      if (init.value != null) {
        _value.text = editText(init.value!);
        if (init.type == FsType.timestamp) _date = parseIso(init.value!['timestampValue']);
      }
    } else {
      _op = 'EQUAL';
    }
  }

  FsType get _type => _field?.type ?? FsType.string;

  void _selectField(FieldInfo f) {
    setState(() {
      _field = f;
      _op = opsFor(f.type).first;
      _value.clear();
      _date = null;
    });
  }

  Map<String, dynamic>? _parse() {
    if (_op == 'IS_NULL' || _op == 'IS_NOT_NULL') return null;
    final t = _value.text.trim();
    switch (_type) {
      case FsType.integer:
      case FsType.double:
        final n = num.tryParse(t.replaceAll(',', '.'));
        if (n == null) throw const FormatException('Escribe un número');
        return n is int ? {'integerValue': '$n'} : {'doubleValue': n};
      case FsType.boolean:
        return {'booleanValue': t == 'true' || t == 'sí'};
      case FsType.timestamp:
        if (_date == null) throw const FormatException('Elige una fecha');
        return {'timestampValue': _date!.toUtc().toIso8601String()};
      case FsType.reference:
        return {'referenceValue': t};
      case FsType.array:
        // Para listas, el elemento puede ser número o texto.
        return guessValue(t);
      case FsType.string:
        return {'stringValue': _value.text};
      default:
        return guessValue(t);
    }
  }

  void _apply([Map<String, dynamic>? direct]) {
    final f = _customField ? FieldInfo(_custom.text.trim(), FsType.string) : _field;
    if (f == null || f.path.isEmpty) {
      toast(context, 'Elige un campo');
      return;
    }
    try {
      final v = direct ?? _parse();
      Navigator.pop(context, Cond(f.path, _op, v, type: f.type));
    } on FormatException catch (e) {
      toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.fields
        .where((f) => f.type != FsType.map && f.type != FsType.bytes && f.type != FsType.geopoint)
        .where((f) => _fieldQuery.isEmpty || f.path.toLowerCase().contains(_fieldQuery))
        .toList()
      ..sort((a, b) => b.seen != a.seen ? b.seen.compareTo(a.seen) : a.path.compareTo(b.path));
    final f = _field;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(f == null ? '¿Por qué campo filtras?' : 'Filtrar por ${f.path}', style: display(22, weight: FontWeight.w600)),
            const SizedBox(height: 14),

            // ---------- Paso 1: campo
            if (f == null && !_customField) ...[
              if (widget.fields.length > 10)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded, color: C.muted), hintText: 'Buscar campo'),
                    onChanged: (v) => setState(() => _fieldQuery = v.toLowerCase()),
                  ),
                ),
              if (fields.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('No he encontrado campos en los documentos cargados.', style: TextStyle(color: C.muted)),
                ),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final x in fields)
                  ActionChip(
                    avatar: Icon(typeIcon(x.type), size: 17, color: typeColor(x.type)),
                    label: Text(x.path),
                    onPressed: () => _selectField(x),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.edit_rounded, size: 17, color: C.muted),
                  label: const Text('Otro campo…'),
                  onPressed: () => setState(() => _customField = true),
                ),
              ]),
            ],
            if (_customField) ...[
              TextField(
                controller: _custom,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nombre del campo', helperText: 'Para campos dentro de mapas: perfil.ciudad'),
              ),
              const SizedBox(height: 12),
              TextField(controller: _value, decoration: const InputDecoration(labelText: 'Es igual a')),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => _apply(guessValue(_value.text)), child: const Text('Aplicar filtro')),
            ],

            // ---------- Paso 2 y 3: condición y valor
            if (f != null) ...[
              Row(children: [
                Icon(typeIcon(f.type), size: 18, color: typeColor(f.type)),
                const SizedBox(width: 6),
                Text('Campo de tipo ${f.type.label}', style: const TextStyle(color: C.muted)),
                const Spacer(),
                TextButton(onPressed: () => setState(() => _field = null), child: const Text('Cambiar campo')),
              ]),
              const SizedBox(height: 8),
              if (f.type == FsType.boolean) ...[
                Row(children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _apply({'booleanValue': true}),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Sí (true)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _apply({'booleanValue': false}),
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('No (false)'),
                    ),
                  ),
                ]),
              ] else ...[
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final o in opsFor(f.type))
                    ChoiceChip(label: Text(opLabel(o, f.type)), selected: _op == o, onSelected: (_) => setState(() => _op = o)),
                ]),
                const SizedBox(height: 14),
                if (_op != 'IS_NULL' && _op != 'IS_NOT_NULL') ...[
                  if (f.type == FsType.timestamp)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event_rounded),
                      label: Text(_date == null ? 'Elegir fecha' : fmtDate(_date)),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _date ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _date = d);
                      },
                    )
                  else
                    TextField(
                      controller: _value,
                      autofocus: f.topValues.isEmpty,
                      keyboardType: f.type == FsType.integer || f.type == FsType.double
                          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                          : TextInputType.text,
                      decoration: InputDecoration(
                        labelText: f.type == FsType.array ? 'Elemento' : 'Valor',
                        hintText: f.type == FsType.string ? 'Escribe o toca un valor de abajo' : null,
                      ),
                      onSubmitted: (_) => _apply(),
                    ),
                  if (f.topValues.isNotEmpty && f.type != FsType.timestamp) ...[
                    const SizedBox(height: 14),
                    const Text('VALORES QUE APARECEN', style: TextStyle(fontSize: 11, letterSpacing: 1.4, color: C.muted, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in f.topValues)
                        ActionChip(
                          label: Text(e.key.length > 32 ? '${e.key.substring(0, 32)}…' : e.key),
                          avatar: f.counts[e.key]! > 1
                              ? CircleAvatar(
                                  backgroundColor: C.surface3,
                                  child: Text('${f.counts[e.key]}', style: const TextStyle(fontSize: 10, color: C.text)))
                              : null,
                          onPressed: _op == 'EQUAL' || _op == 'ARRAY_CONTAINS' || _op == 'NOT_EQUAL'
                              ? () => _apply(e.value)
                              : () => setState(() => _value.text = editText(e.value)),
                        ),
                    ]),
                  ],
                ],
                const SizedBox(height: 18),
                FilledButton(onPressed: _apply, child: const Text('Aplicar filtro')),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}
