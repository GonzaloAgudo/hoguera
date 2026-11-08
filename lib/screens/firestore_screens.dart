import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../services/firestore_value.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'collection_screen.dart';

// ============================================================ Raíz (bases de datos + colecciones)

class FirestoreRoot extends StatefulWidget {
  const FirestoreRoot({super.key, required this.project});
  final String project;

  @override
  State<FirestoreRoot> createState() => _FirestoreRootState();
}

class _FirestoreRootState extends State<FirestoreRoot> {
  String? _db;
  final _key = GlobalKey<AsyncViewState<List<String>>>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const SvcTitle(Svc.firestore)),
      body: AsyncView<List<String>>(
        load: () => listDatabases(widget.project),
        builder: (context, dbs, _) {
          if (dbs.isEmpty) {
            return const EmptyView('Este proyecto no tiene ninguna base de datos de Firestore.');
          }
          _db ??= dbs.first;
          return Column(children: [
            if (dbs.length > 1)
              Padding(
                padding: const EdgeInsets.all(12),
                child: DropdownButtonFormField<String>(
                  initialValue: _db,
                  decoration: const InputDecoration(labelText: 'Base de datos', border: OutlineInputBorder()),
                  items: dbs.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                  onChanged: (v) => setState(() {
                    _db = v;
                    _key.currentState?.reload();
                  }),
                ),
              ),
            Expanded(
              child: AsyncView<List<String>>(
                key: _key,
                load: () => listCollectionIds(widget.project, _db!),
                builder: (context, cols, _) => _CollectionList(
                  project: widget.project,
                  db: _db!,
                  parentDoc: null,
                  cols: cols,
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _CollectionList extends StatelessWidget {
  const _CollectionList({required this.project, required this.db, required this.parentDoc, required this.cols});
  final String project;
  final String db;
  final String? parentDoc;
  final List<String> cols;

  @override
  Widget build(BuildContext context) {
    if (cols.isEmpty) return const EmptyView('No hay colecciones.');
    return ListView(children: [
      for (final c in cols)
        ListTile(
          leading: Icon(Icons.folder_rounded, color: Svc.firestore.color),
          title: Text(c),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CollectionScreen(
                project: project,
                db: db,
                path: parentDoc == null ? c : '$parentDoc/$c',
              ),
            ),
          ),
        ),
    ]);
  }
}

// ============================================================ Documento

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({super.key, required this.project, required this.db, required this.path});
  final String project;
  final String db;
  final String path;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  final _key = GlobalKey<AsyncViewState<_DocData>>();
  bool _changed = false;

  Future<_DocData> _load() async {
    Map<String, dynamic>? doc;
    try {
      doc = await getDocument(widget.project, widget.db, widget.path);
    } catch (e) {
      if (!e.toString().contains('404')) rethrow;
    }
    final subs = await listCollectionIds(widget.project, widget.db, docPath: widget.path);
    return _DocData(doc, subs);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Borrar documento',
        'Se borrará "${widget.path}". Sus subcolecciones NO se borran. No se puede deshacer.',
        ok: 'Borrar')) {
      return;
    }
    if (!mounted) return;
    final ok = await runAction(context, () => deleteDocument(widget.project, widget.db, widget.path),
        done: 'Documento borrado');
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.path.split('/').last;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: SvcTitle(Svc.firestore, title: id, subtitle: widget.path),
          actions: [
            IconButton(
              tooltip: 'Copiar como JSON',
              icon: const Icon(Icons.data_object),
              onPressed: () async {
                final d = _key.currentState == null ? null : await _load();
                final f = (d?.doc?['fields'] as Map?)?.cast<String, dynamic>() ?? {};
                if (!context.mounted) return;
                copy(
                    context,
                    const JsonEncoder.withIndent('  ')
                        .convert(f.map((k, v) => MapEntry(k, toPlain((v as Map).cast<String, dynamic>())))));
              },
            ),
            IconButton(tooltip: 'Borrar', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          ],
        ),
        body: AsyncView<_DocData>(
          key: _key,
          load: _load,
          builder: (context, data, reload) {
            final fields = (data.doc?['fields'] as Map?)?.cast<String, dynamic>() ?? {};
            final keys = fields.keys.toList()..sort();
            return ListView(padding: const EdgeInsets.only(bottom: 88), children: [
              if (data.doc != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Creado ${fmtDate(parseIso(data.doc!['createTime']))} · Actualizado ${fmtDate(parseIso(data.doc!['updateTime']))}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (data.doc == null)
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Este documento no existe, solo tiene subcolecciones.'),
                ),
              for (final k in keys)
                _FieldTile(
                    name: k,
                    value: (fields[k] as Map).cast<String, dynamic>(),
                    project: widget.project,
                    db: widget.db,
                    docPath: widget.path),
              if (data.subs.isNotEmpty) ...[
                const Divider(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text('Subcolecciones', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                for (final c in data.subs)
                  ListTile(
                    leading: Icon(Icons.folder_rounded, color: Svc.firestore.color),
                    title: Text(c),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CollectionScreen(
                            project: widget.project, db: widget.db, path: '${widget.path}/$c'),
                      ),
                    ),
                  ),
              ],
            ]);
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.edit),
          label: const Text('Editar'),
          onPressed: () async {
            Map<String, dynamic>? doc;
            try {
              doc = await getDocument(widget.project, widget.db, widget.path);
            } catch (_) {}
            if (!context.mounted) return;
            final saved = await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => DocEditor(
                  project: widget.project,
                  db: widget.db,
                  docPath: widget.path,
                  initial: (doc?['fields'] as Map?)?.cast<String, dynamic>() ?? {},
                ),
              ),
            );
            if (saved == true) {
              _changed = true;
              _key.currentState?.reload();
            }
          },
        ),
      ),
    );
  }
}

class _DocData {
  _DocData(this.doc, this.subs);
  final Map<String, dynamic>? doc;
  final List<String> subs;
}

class _FieldTile extends StatelessWidget {
  const _FieldTile({
    required this.name,
    required this.value,
    required this.project,
    required this.db,
    required this.docPath,
  });
  final String name;
  final Map<String, dynamic> value;
  final String project;
  final String db;
  final String docPath;

  String get _collection => docPath.substring(0, docPath.lastIndexOf('/'));

  void _filterBy(BuildContext context, String op, Map<String, dynamic> v) {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CollectionScreen(
          project: project,
          db: db,
          path: _collection,
          initialConds: [Cond(name, op, v, type: typeOf(v))],
        ),
      ),
    );
  }

  void _actions(BuildContext context, String text) {
    final t = typeOf(value);
    final colName = _collection.split('/').last;
    final filterable = const {FsType.string, FsType.integer, FsType.double, FsType.boolean, FsType.reference, FsType.timestamp}
        .contains(t);
    final elements = t == FsType.array
        ? ((value['arrayValue']?['values'] as List?) ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .where((e) => typeOf(e) != FsType.map && typeOf(e) != FsType.array)
            .take(8)
            .toList()
        : <Map<String, dynamic>>[];
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(name, style: display(20, weight: FontWeight.w600)),
          ),
          if (filterable)
            ListTile(
              leading: Icon(Icons.filter_alt_rounded, color: Svc.firestore.color),
              title: Text('Ver todos los de «$colName» con este $name'),
              subtitle: Text('$name = ${valueLabel(value)}', maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _filterBy(ctx, 'EQUAL', value),
            ),
          for (final e in elements)
            ListTile(
              leading: Icon(Icons.filter_alt_rounded, color: Svc.firestore.color),
              title: Text('Ver los de «$colName» cuyo $name contiene ${valueLabel(e)}',
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _filterBy(ctx, 'ARRAY_CONTAINS', e),
            ),
          ListTile(
            leading: const Icon(Icons.copy_rounded),
            title: const Text('Copiar valor'),
            onTap: () {
              Navigator.pop(ctx);
              copy(context, text);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = typeOf(value);
    final nested = t == FsType.map || t == FsType.array;
    final text = nested ? const JsonEncoder.withIndent('  ').convert(toPlain(value)) : editText(value);
    final color = typeColor(t);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _actions(context, text),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(typeIcon(t), size: 15, color: color),
                const SizedBox(width: 6),
                Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
                Text(t.label, style: const TextStyle(color: C.muted, fontSize: 11.5)),
                const SizedBox(width: 4),
                const Icon(Icons.more_vert_rounded, size: 16, color: C.muted),
              ]),
              const SizedBox(height: 4),
              Text(
                t == FsType.timestamp ? '${fmtDate(parseIso(text))}   ($text)' : (t == FsType.nulo ? 'null' : text),
                style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: color == C.muted ? C.text : color),
                maxLines: nested ? 30 : 8,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ============================================================ Editor

class DocEditor extends StatefulWidget {
  const DocEditor({
    super.key,
    required this.project,
    required this.db,
    this.docPath,
    this.collectionPath,
    this.initial = const {},
  });
  final String project;
  final String db;

  /// Documento existente a editar...
  final String? docPath;

  /// ...o colección donde crear uno nuevo.
  final String? collectionPath;
  final Map<String, dynamic> initial;

  @override
  State<DocEditor> createState() => _DocEditorState();
}

class _DocEditorState extends State<DocEditor> {
  late final List<FsField> _fields;
  final _id = TextEditingController();
  bool _saving = false;

  bool get _isNew => widget.docPath == null;

  @override
  void initState() {
    super.initState();
    final keys = widget.initial.keys.toList()..sort();
    _fields = [
      for (final k in keys)
        FsField(
          k,
          typeOf((widget.initial[k] as Map).cast<String, dynamic>()),
          editText((widget.initial[k] as Map).cast<String, dynamic>()),
        ),
    ];
    if (_fields.isEmpty) _fields.add(FsField('', FsType.string, ''));
  }

  Future<void> _save() async {
    final out = <String, dynamic>{};
    try {
      for (final f in _fields) {
        final name = f.name.trim();
        if (name.isEmpty) continue;
        if (out.containsKey(name)) throw FormatException('Campo repetido: $name');
        try {
          out[name] = parseField(f.type, f.text);
        } on FormatException catch (e) {
          throw FormatException('$name: ${e.message}');
        }
      }
    } on FormatException catch (e) {
      toast(context, e.message);
      return;
    }
    setState(() => _saving = true);
    final ok = await runAction(context, () async {
      if (_isNew) {
        await createDocument(widget.project, widget.db, widget.collectionPath!, _id.text.trim(), out);
      } else {
        await saveDocument(widget.project, widget.db, widget.docPath!, out);
      }
    }, done: 'Guardado');
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Nuevo documento' : 'Editar ${widget.docPath!.split('/').last}'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save),
            label: const Text('Guardar'),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 100), children: [
        if (_isNew)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: _id,
              decoration: const InputDecoration(
                labelText: 'ID del documento',
                helperText: 'Déjalo vacío para un ID automático',
                border: OutlineInputBorder(),
              ),
            ),
          ),
        for (var i = 0; i < _fields.length; i++) _fieldCard(i),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => setState(() => _fields.add(FsField('', FsType.string, ''))),
          icon: const Icon(Icons.add),
          label: const Text('Añadir campo'),
        ),
      ]),
    );
  }

  Widget _fieldCard(int i) {
    final f = _fields[i];
    final multiline = f.type == FsType.map || f.type == FsType.array || f.type == FsType.string;
    return Card(
      key: ObjectKey(f),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: TextFormField(
                initialValue: f.name,
                decoration: const InputDecoration(labelText: 'Campo', isDense: true),
                onChanged: (v) => f.name = v,
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<FsType>(
              value: f.type,
              items: FsType.values.map((t) => DropdownMenuItem(value: t, child: Text(t.label))).toList(),
              onChanged: (t) => setState(() {
                f.type = t!;
                if (t == FsType.boolean && f.text != 'true' && f.text != 'false') f.text = 'false';
                if (t == FsType.timestamp && DateTime.tryParse(f.text) == null) {
                  f.text = DateTime.now().toUtc().toIso8601String();
                }
              }),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _fields.removeAt(i)),
            ),
          ]),
          if (f.type == FsType.boolean)
            SwitchListTile(
              title: Text(f.text),
              value: f.text == 'true',
              onChanged: (v) => setState(() => f.text = '$v'),
            )
          else if (f.type != FsType.nulo)
            TextFormField(
              key: ValueKey('${f.hashCode}-${f.type}'),
              initialValue: f.text,
              minLines: 1,
              maxLines: multiline ? 12 : 1,
              keyboardType: f.type == FsType.integer || f.type == FsType.double
                  ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                  : TextInputType.multiline,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: 'Valor',
                isDense: true,
                helperText: switch (f.type) {
                  FsType.map => 'JSON: {"clave": "valor"}',
                  FsType.array => 'JSON: [1, "dos", true]',
                  FsType.timestamp => 'ISO 8601: 2026-01-31T10:00:00Z',
                  FsType.geopoint => 'latitud, longitud',
                  FsType.reference => 'projects/.../databases/(default)/documents/col/doc',
                  _ => null,
                },
              ),
              onChanged: (v) => f.text = v,
            ),
        ]),
      ),
    );
  }
}
