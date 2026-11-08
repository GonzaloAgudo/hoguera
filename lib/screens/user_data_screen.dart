import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../services/firestore_value.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'collection_screen.dart';
import 'firestore_screens.dart';

/// Nombres de campo que suelen apuntar a una persona.
final _userish = RegExp(
    r'(user|uid|usuario|owner|autor|author|alumno|student|estudiante|email|correo|mail|cliente|customer|member|miembro|profile|perfil|creat|player|jugador|persona|account|cuenta|profesor|teacher|empleado|socio|paciente|id$)',
    caseSensitive: false);
final _emailish = RegExp(r'(email|correo|mail)', caseSensitive: false);
final _idish = RegExp(r'^[A-Za-z0-9_\-]{6,64}$');

/// Una ficha de la persona (documento que la representa).
class _PersonDoc {
  _PersonDoc(this.doc, this.reason);
  final Map<String, dynamic> doc;
  final String reason;
  String get path => relPath(doc['name']);
}

/// Un grupo de resultados: documentos de una colección relacionados con la persona.
class _Group {
  _Group(this.path, this.via, {this.cond, this.isSub = false});
  final String path; // ruta de la colección
  final String via; // explicación
  final Cond? cond; // filtro para abrir la colección
  final bool isSub;
  final List<Map<String, dynamic>> docs = [];
  String get name => path.split('/').last;
}

/// Busca a una persona por email / UID / ID y reúne todos sus datos de Firestore.
class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.project, this.email, this.uid, this.query});
  final String project;
  final String? email;
  final String? uid;

  /// Texto libre: email, UID o ID.
  final String? query;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  String? _db;
  String? _email;
  Map<String, dynamic>? _authUser;
  final Set<String> _ids = {};
  final List<_PersonDoc> _people = [];
  final List<_Group> _groups = [];
  String _status = '';
  bool _done = false;
  Object? _error;

  String get p => widget.project;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _step(String s) {
    if (mounted) setState(() => _status = s);
  }

  Future<void> _run() async {
    setState(() {
      _done = false;
      _error = null;
      _authUser = null;
      _ids.clear();
      _people.clear();
      _groups.clear();
    });
    try {
      final q = widget.query?.trim();
      _email = widget.email ?? (q != null && q.contains('@') ? q.toLowerCase() : null);
      if (widget.uid != null) _ids.add(widget.uid!);
      if (q != null && !q.contains('@') && q.isNotEmpty) _ids.add(q);

      // 1) Authentication: correo ↔ UID
      _step('Buscando en Authentication…');
      try {
        final key = _email ?? (_ids.isEmpty ? null : _ids.first);
        if (key != null) {
          final r = await searchUser(p, key);
          if (r.isNotEmpty) {
            _authUser = r.first;
            _ids.add('${_authUser!['localId']}');
            _email ??= (_authUser!['email'] as String?)?.toLowerCase();
          }
        }
      } catch (_) {}

      // 2) Colecciones y muestra de campos
      _step('Leyendo la estructura de Firestore…');
      final dbs = await listDatabases(p);
      if (dbs.isEmpty) {
        setState(() => _done = true);
        return;
      }
      _db = dbs.first;
      final cols = await listCollectionIds(p, _db!);
      final samples = <String, Map<String, FieldInfo>>{};
      await Future.wait(cols.map((c) async {
        try {
          samples[c] = inferFields((await listDocuments(p, _db!, c, pageSize: 30)).docs);
        } catch (_) {
          samples[c] = {};
        }
      }));

      // 3) Fichas de la persona: doc con ID = UID, o con su email en un campo
      _step('Buscando su ficha…');
      final seenPeople = <String>{};
      void addPerson(Map<String, dynamic> d, String reason) {
        if (seenPeople.add(d['name'])) _people.add(_PersonDoc(d, reason));
      }

      await Future.wait(cols.map((c) async {
        for (final id in _ids.toList()) {
          try {
            addPerson(await getDocument(p, _db!, '$c/$id'), 'su ID es ${_short(id)}');
          } catch (_) {}
        }
        if (_email == null) return;
        final emailFields = samples[c]!.values.where((f) =>
            f.type == FsType.string && (_emailish.hasMatch(f.path) || f.values.keys.any((v) => v.contains('@'))));
        await Future.wait(emailFields.take(4).map((f) async {
          for (final variant in {_email!, widget.query?.trim() ?? _email!}) {
            try {
              final r = await runQuery(p, _db!, c,
                  filters: [QFilter(f.path, 'EQUAL', {'stringValue': variant})], limit: 20);
              for (final d in r) {
                addPerson(d, 'su ${f.path} es el correo');
              }
            } catch (_) {}
          }
        }));
      }));

      // Los IDs de sus fichas y sus campos tipo uid también la identifican.
      for (final pd in _people) {
        _ids.add(pd.path.split('/').last);
        final fields = (pd.doc['fields'] as Map?)?.cast<String, dynamic>() ?? {};
        for (final e in fields.entries) {
          final v = (e.value as Map)['stringValue'];
          if (v is String && _idish.hasMatch(v) && RegExp(r'(uid|user|id)', caseSensitive: false).hasMatch(e.key)) {
            _ids.add(v);
          }
        }
      }
      if (mounted) setState(() {});

      // 4) Documentos que apuntan a cualquiera de sus identificadores
      _step('Buscando sus datos en ${cols.length} colecciones…');
      final peopleNames = _people.map((x) => x.doc['name']).toSet();
      final ids = _ids.take(6).toList();
      await Future.wait(cols.map((c) async {
        final fields = samples[c]!.values.where((f) {
          if (f.type == FsType.string) {
            final lens = f.values.keys.map((v) => v.length).toSet();
            return _userish.hasMatch(f.path) ||
                f.values.keys.any((v) => ids.contains(v) || v == _email) ||
                ids.any((id) => lens.contains(id.length) && f.values.keys.every((v) => _idish.hasMatch(v)));
          }
          if (f.type == FsType.array || f.type == FsType.reference) return _userish.hasMatch(f.path);
          return false;
        }).toList()
          ..sort((a, b) => (_userish.hasMatch(b.path) ? 1 : 0).compareTo(_userish.hasMatch(a.path) ? 1 : 0));

        final queries = <(String, String, Map<String, dynamic>)>[];
        for (final f in fields) {
          if (f.type == FsType.string) {
            for (final id in ids) {
              queries.add((f.path, 'EQUAL', {'stringValue': id}));
            }
            if (_email != null && (_emailish.hasMatch(f.path) || f.values.keys.any((v) => v.contains('@')))) {
              queries.add((f.path, 'EQUAL', {'stringValue': _email!}));
            }
          } else if (f.type == FsType.array) {
            for (final id in ids) {
              queries.add((f.path, 'ARRAY_CONTAINS', {'stringValue': id}));
            }
          } else if (f.type == FsType.reference) {
            final ref = f.values.values.firstOrNull?['referenceValue'] as String?;
            if (ref != null) {
              final base = ref.substring(0, ref.lastIndexOf('/'));
              for (final id in ids) {
                queries.add((f.path, 'EQUAL', {'referenceValue': '$base/$id'}));
              }
            }
          }
        }
        final byField = <String, _Group>{};
        await Future.wait(queries.take(24).map((qq) async {
          try {
            final r = await runQuery(p, _db!, c, filters: [QFilter(qq.$1, qq.$2, qq.$3)], limit: 200);
            final docs = r.where((d) => !peopleNames.contains(d['name'])).toList();
            if (docs.isEmpty) return;
            final g = byField.putIfAbsent(
                '${qq.$1}=${valueLabel(qq.$3)}',
                () => _Group(c, 'por ${qq.$1} = ${_short(valueLabel(qq.$3))}',
                    cond: Cond(qq.$1, qq.$2, qq.$3, type: typeOf(qq.$3))));
            g.docs.addAll(docs);
          } catch (_) {}
        }));
        if (byField.isNotEmpty && mounted) setState(() => _groups.addAll(byField.values));
      }));

      // 5) Subcolecciones de sus fichas (p. ej. usuarios/{uid}/calificaciones)
      _step('Revisando subcolecciones de su ficha…');
      await Future.wait(_people.map((pd) async {
        try {
          final subs = await listCollectionIds(p, _db!, docPath: pd.path);
          await Future.wait(subs.map((s) async {
            try {
              final page = await listDocuments(p, _db!, '${pd.path}/$s', pageSize: 50);
              if (page.docs.isEmpty) return;
              final g = _Group('${pd.path}/$s', 'subcolección de ${pd.path}', isSub: true)..docs.addAll(page.docs);
              if (mounted) setState(() => _groups.add(g));
            } catch (_) {}
          }));
        } catch (_) {}
      }));

      _groups.sort((a, b) => b.docs.length.compareTo(a.docs.length));
      if (mounted) setState(() => _done = true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String _short(String s) => s.length > 24 ? '${s.substring(0, 22)}…' : s;

  void _openDoc(Map<String, dynamic> d) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DocumentScreen(project: p, db: _db!, path: relPath(d['name']))),
      );

  @override
  Widget build(BuildContext context) {
    final title = _email ?? widget.query ?? widget.uid ?? 'Persona';
    return Scaffold(
      appBar: AppBar(title: SvcTitle(Svc.firestore, title: 'Persona', subtitle: title)),
      body: _error != null
          ? ErrorView(error: _error!, onRetry: _run)
          : RefreshIndicator(
              onRefresh: _run,
              child: ListView(padding: const EdgeInsets.only(bottom: 48), children: [
                _personCard(title),
                if (!_done)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: Row(children: [
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_status, style: const TextStyle(color: C.muted))),
                    ]),
                  ),
                if (_people.isNotEmpty) ...[
                  const SectionLabel('Sus fichas'),
                  for (final pd in _people)
                    DocCard(doc: pd.doc, note: pd.path.split('/').first, onTap: () => _openDoc(pd.doc)),
                ],
                if (_done && _groups.isEmpty && _people.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No he encontrado datos de esta persona en Firestore.\n\n'
                      'Busco su ficha (documento con su UID como ID o con su correo en un campo) y '
                      'después documentos con campos como userId, uid, alumno, email… que apunten a ella.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: C.muted, height: 1.4),
                    ),
                  ),
                for (final g in _groups) ..._groupSection(g),
              ]),
            ),
    );
  }

  Widget _personCard(String title) {
    final u = _authUser;
    return Panel(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          u?['photoUrl'] != null
              ? CircleAvatar(radius: 26, backgroundImage: NetworkImage(u!['photoUrl']))
              : Monogram(u?['displayName'] ?? title, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${u?['displayName'] ?? _email ?? title}',
                  style: display(19, weight: FontWeight.w600), overflow: TextOverflow.ellipsis),
              if (_email != null && u?['displayName'] != null)
                Text(_email!, style: const TextStyle(color: C.muted, fontSize: 13), overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (u != null)
                  Pill('en Authentication', color: Svc.auth.color)
                else if (_status != 'Buscando en Authentication…')
                  const Pill('no está en Authentication', color: C.muted),
                if (_done) Pill('${_groups.fold<int>(0, (a, g) => a + g.docs.length)} documentos', color: Svc.firestore.color),
              ]),
            ]),
          ),
        ]),
        if (_ids.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('IDENTIFICADORES', style: TextStyle(fontSize: 11, letterSpacing: 1.4, color: C.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final id in _ids)
              ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.key_rounded, size: 15, color: C.flame),
                label: Text(_short(id), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                onPressed: () => copy(context, id),
              ),
          ]),
        ],
      ]),
    );
  }

  List<Widget> _groupSection(_Group g) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 8, 4),
          child: Row(children: [
            Icon(g.isSub ? Icons.subdirectory_arrow_right_rounded : Icons.folder_rounded, size: 18, color: Svc.firestore.color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${g.name} · ${g.docs.length}${g.docs.length >= 200 ? '+' : ''}',
                    style: display(17, weight: FontWeight.w600, spacing: -0.2)),
                Text(g.via, style: const TextStyle(color: C.muted, fontSize: 12), overflow: TextOverflow.ellipsis),
              ]),
            ),
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CollectionScreen(
                    project: p,
                    db: _db!,
                    path: g.path,
                    initialConds: g.cond == null ? const [] : [g.cond!],
                  ),
                ),
              ),
              child: const Text('Ver todo'),
            ),
          ]),
        ),
        for (final d in g.docs.take(6))
          DocCard(doc: d, highlight: g.cond == null ? const {} : {g.cond!.field}, onTap: () => _openDoc(d)),
        if (g.docs.length > 6)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            child: Text('…y ${g.docs.length - 6} más. Pulsa «Ver todo» para filtrarlos u ordenarlos.',
                style: const TextStyle(color: C.muted, fontSize: 12)),
          ),
      ];
}

/// Usuarios de Authentication por proyecto, para las sugerencias (se cargan una vez).
final Map<String, Future<List<Map<String, dynamic>>>> _usersCache = {};

Future<List<Map<String, dynamic>>> allUsers(String project) {
  return _usersCache.putIfAbsent(project, () async {
    try {
      final out = <Map<String, dynamic>>[];
      String? token;
      do {
        final page = await listUsers(project, pageToken: token, max: 1000);
        out.addAll(page.users);
        token = page.next;
      } while (token != null && token.isNotEmpty && out.length < 20000);
      return out;
    } catch (_) {
      _usersCache.remove(project);
      rethrow;
    }
  });
}

/// Texto con las letras buscadas resaltadas.
Widget highlighted(String text, String q, {TextStyle? style}) {
  final base = style ?? const TextStyle(color: C.text, fontSize: 15);
  if (q.isEmpty) return Text(text, style: base, overflow: TextOverflow.ellipsis, maxLines: 1);
  final lower = text.toLowerCase();
  final spans = <TextSpan>[];
  var i = 0;
  while (true) {
    final j = lower.indexOf(q, i);
    if (j < 0) {
      spans.add(TextSpan(text: text.substring(i)));
      break;
    }
    if (j > i) spans.add(TextSpan(text: text.substring(i, j)));
    spans.add(TextSpan(
        text: text.substring(j, j + q.length),
        style: const TextStyle(color: C.flame, fontWeight: FontWeight.w800)));
    i = j + q.length;
  }
  return Text.rich(TextSpan(style: base, children: spans), overflow: TextOverflow.ellipsis, maxLines: 1);
}

/// Barra para buscar a una persona: autocompleta con los usuarios del proyecto.
class PersonSearchBar extends StatefulWidget {
  const PersonSearchBar({super.key, required this.project});
  final String project;

  @override
  State<PersonSearchBar> createState() => _PersonSearchBarState();
}

class _PersonSearchBarState extends State<PersonSearchBar> {
  final _ctrl = SearchController();
  List<Map<String, dynamic>>? _users;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    allUsers(widget.project).then((u) {
      if (mounted) setState(() => _users = u);
    }, onError: (_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _open({String? query, Map<String, dynamic>? user}) {
    final q = query?.trim() ?? '';
    if (user == null && q.isEmpty) return;
    if (_ctrl.isOpen) _ctrl.closeView('${user?['email'] ?? q}');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => user != null
            ? PersonScreen(
                project: widget.project,
                uid: '${user['localId']}',
                email: (user['email'] as String?)?.toLowerCase(),
              )
            : PersonScreen(project: widget.project, query: q),
      ),
    );
  }

  static int _score(Map<String, dynamic> u, String q) {
    final email = '${u['email'] ?? ''}'.toLowerCase();
    final name = '${u['displayName'] ?? ''}'.toLowerCase();
    if (email.startsWith(q) || name.startsWith(q)) return 0;
    if (name.split(' ').any((w) => w.startsWith(q))) return 1;
    return 2;
  }

  List<Widget> _suggestions(String raw) {
    final q = raw.trim().toLowerCase();
    final users = _users;
    if (users == null) {
      return [
        if (!_failed)
          const ListTile(
            leading: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            title: Text('Cargando usuarios…', style: TextStyle(color: C.muted)),
          )
        else
          const ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('No he podido cargar los usuarios. Escribe el correo completo y pulsa buscar.'),
          ),
      ];
    }
    if (q.isEmpty) {
      return [
        ListTile(
          leading: const Icon(Icons.people_alt_rounded, color: C.muted),
          title: Text('${users.length} usuarios. Escribe unas letras del correo, nombre o UID.',
              style: const TextStyle(color: C.muted)),
        ),
      ];
    }
    final matches = users.where((u) {
      final hay =
          '${u['email'] ?? ''} ${u['displayName'] ?? ''} ${u['localId']} ${u['phoneNumber'] ?? ''}'.toLowerCase();
      return hay.contains(q);
    }).toList()
      ..sort((a, b) {
        final c = _score(a, q).compareTo(_score(b, q));
        return c != 0
            ? c
            : '${a['email'] ?? a['displayName'] ?? ''}'.compareTo('${b['email'] ?? b['displayName'] ?? ''}');
      });
    return [
      if (matches.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Text(
            matches.length == 1 ? '1 PERSONA' : '${matches.length} PERSONAS',
            style: const TextStyle(fontSize: 11.5, letterSpacing: 1.2, color: C.muted, fontWeight: FontWeight.w700),
          ),
        ),
      for (final u in matches.take(60))
        ListTile(
          leading: u['photoUrl'] != null
              ? CircleAvatar(backgroundImage: NetworkImage(u['photoUrl']))
              : Monogram('${u['displayName'] ?? u['email'] ?? '?'}', size: 40),
          title: highlighted('${u['email'] ?? u['phoneNumber'] ?? u['localId']}', q,
              style: const TextStyle(color: C.text, fontSize: 15, fontWeight: FontWeight.w500)),
          subtitle: highlighted(
              u['displayName'] != null ? '${u['displayName']} · ${u['localId']}' : '${u['localId']}', q,
              style: const TextStyle(color: C.muted, fontSize: 12.5)),
          trailing: const Icon(Icons.chevron_right_rounded, color: C.muted),
          onTap: () => _open(user: u),
        ),
      if (matches.length > 60)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('…y ${matches.length - 60} más. Escribe más letras para afinar.',
              style: const TextStyle(color: C.muted, fontSize: 12.5)),
        ),
      if (matches.isEmpty)
        ListTile(
          leading: const Icon(Icons.travel_explore_rounded, color: C.flame),
          title: Text('Buscar «${raw.trim()}» en Firestore'),
          subtitle: const Text('No está en Authentication; busco su correo o ID en los datos'),
          onTap: () => _open(query: raw),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: SearchAnchor(
        searchController: _ctrl,
        viewBackgroundColor: C.surface,
        viewSurfaceTintColor: Colors.transparent,
        dividerColor: C.line,
        isFullScreen: true,
        viewHintText: 'Correo, nombre o UID',
        headerTextStyle: const TextStyle(color: C.text, fontSize: 17),
        headerHintStyle: const TextStyle(color: C.muted, fontSize: 17),
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.search,
        viewOnSubmitted: (v) => _open(query: v),
        builder: (context, controller) => Material(
          color: C.surface2,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: controller.openView,
            child: Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
              child: Row(children: [
                const Icon(Icons.person_search_rounded, color: C.flame),
                const SizedBox(width: 12),
                const Expanded(
                    child: Text('Buscar persona: correo, nombre o UID', style: TextStyle(color: C.muted))),
                if (_users != null) Text('${_users!.length}', style: const TextStyle(color: C.muted, fontSize: 12)),
              ]),
            ),
          ),
        ),
        suggestionsBuilder: (context, controller) => _suggestions(controller.text),
      ),
    );
  }
}
