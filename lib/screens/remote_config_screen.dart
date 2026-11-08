import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

/// Un parámetro con el mapa donde vive (raíz o grupo).
class _Param {
  _Param(this.key, this.data, this.container, this.group);
  final String key;
  final Map<String, dynamic> data;
  final Map<String, dynamic> container;
  final String? group;
}

const _types = ['STRING', 'BOOLEAN', 'NUMBER', 'JSON'];
const _typeLabels = {'STRING': 'texto', 'BOOLEAN': 'booleano', 'NUMBER': 'número', 'JSON': 'JSON'};

Color _tagColor(String? c) => switch (c) {
      'BLUE' => const Color(0xFF5B9DFF),
      'BROWN' => const Color(0xFFC08A5B),
      'CYAN' => const Color(0xFF2DD4BF),
      'DEEP_ORANGE' => C.ember,
      'GREEN' => C.ok,
      'INDIGO' => const Color(0xFF7C83FF),
      'LIME' => const Color(0xFF9BE15D),
      'ORANGE' => C.flame,
      'PINK' => const Color(0xFFFF6FA8),
      'PURPLE' => const Color(0xFFB18CFF),
      'TEAL' => const Color(0xFF14B8A6),
      _ => C.muted,
    };

class RemoteConfigScreen extends StatefulWidget {
  const RemoteConfigScreen({super.key, required this.project});
  final String project;

  @override
  State<RemoteConfigScreen> createState() => _RemoteConfigScreenState();
}

class _RemoteConfigScreenState extends State<RemoteConfigScreen> {
  RcTemplate? _t;
  Object? _error;
  bool _dirty = false;
  bool _publishing = false;
  String _q = '';

  String get p => widget.project;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _t = null;
      _error = null;
      _dirty = false;
    });
    try {
      final t = await getRemoteConfig(p);
      if (mounted) setState(() => _t = t);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  List<_Param> get _params {
    final j = _t!.json;
    final out = <_Param>[];
    final root = (j['parameters'] as Map?)?.cast<String, dynamic>();
    if (root != null) {
      for (final e in root.entries) {
        out.add(_Param(e.key, (e.value as Map).cast<String, dynamic>(), root, null));
      }
    }
    final groups = (j['parameterGroups'] as Map?)?.cast<String, dynamic>() ?? {};
    for (final g in groups.entries) {
      final ps = ((g.value as Map)['parameters'] as Map?)?.cast<String, dynamic>() ?? {};
      for (final e in ps.entries) {
        out.add(_Param(e.key, (e.value as Map).cast<String, dynamic>(), ps, g.key));
      }
    }
    out.sort((a, b) => a.key.compareTo(b.key));
    return out;
  }

  List<Map<String, dynamic>> get _conditions =>
      ((_t!.json['conditions'] as List?) ?? []).cast<Map<String, dynamic>>();

  Future<void> _editParam(_Param? param) async {
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ParamEditor(
        param: param,
        conditions: _conditions,
        onSave: (key, data) {
          final j = _t!.json;
          if (param == null) {
            final root = (j['parameters'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
            root[key] = data;
            j['parameters'] = root;
          } else {
            param.container[param.key] = data;
          }
        },
        onDelete: param == null ? null : () => param.container.remove(param.key),
      ),
    );
    if (res == true) setState(() => _dirty = true);
  }

  Future<void> _publish() async {
    if (!await confirm(context, 'Publicar cambios',
        'Los cambios llegarán a todas las apps que usen Remote Config en $p.',
        ok: 'Publicar', danger: false)) {
      return;
    }
    setState(() => _publishing = true);
    if (!mounted) return;
    final ok = await runAction(context, () => publishRemoteConfig(p, _t!), done: 'Publicado');
    if (!mounted) return;
    setState(() => _publishing = false);
    if (ok) _load();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: SvcTitle(Svc.remoteConfig,
              subtitle: _t?.json['version']?['versionNumber'] == null
                  ? null
                  : 'Versión ${_t!.json['version']['versionNumber']}${_dirty ? ' · cambios sin publicar' : ''}'),
          bottom: const TabBar(tabs: [Tab(text: 'Parámetros'), Tab(text: 'Condiciones'), Tab(text: 'Versiones')]),
        ),
        floatingActionButton: _t == null
            ? null
            : _dirty
                ? FloatingActionButton.extended(
                    onPressed: _publishing ? null : _publish,
                    icon: _publishing
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.onEmber))
                        : const Icon(Icons.rocket_launch_rounded),
                    label: const Text('Publicar'),
                  )
                : FloatingActionButton(onPressed: () => _editParam(null), child: const Icon(Icons.add_rounded)),
        body: _error != null
            ? ErrorView(error: _error!, onRetry: _load)
            : _t == null
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                : TabBarView(children: [_paramsTab(), _conditionsTab(), _VersionsTab(project: p, onRolledBack: _load)]),
      ),
    );
  }

  Widget _paramsTab() {
    final ps = _params.where((x) => _q.isEmpty || x.key.toLowerCase().contains(_q)).toList();
    final conds = {for (final c in _conditions) c['name'] as String: c};
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(0, 12, 0, 96), children: [
        if (_dirty)
          Panel(
            color: C.flame.withValues(alpha: 0.08),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, color: C.flame),
              const SizedBox(width: 10),
              const Expanded(child: Text('Tienes cambios sin publicar.')),
              TextButton(onPressed: _load, child: const Text('Descartar')),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded, color: C.muted), hintText: 'Buscar parámetro'),
            onChanged: (v) => setState(() => _q = v.toLowerCase()),
          ),
        ),
        if (ps.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Sin parámetros.'))),
        for (final x in ps)
          Card(
            child: InkWell(
              onTap: () => _editParam(x),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(x.key,
                          style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 14.5)),
                    ),
                    Pill(_typeLabels[x.data['valueType']] ?? 'texto', color: Svc.remoteConfig.color),
                  ]),
                  if (x.group != null) ...[
                    const SizedBox(height: 4),
                    Text('Grupo: ${x.group}', style: const TextStyle(color: C.muted, fontSize: 12)),
                  ],
                  if (x.data['description'] != null) ...[
                    const SizedBox(height: 4),
                    Text('${x.data['description']}', style: const TextStyle(color: C.muted, fontSize: 12.5)),
                  ],
                  const SizedBox(height: 10),
                  _valueLine('Por defecto', x.data['defaultValue'], C.text),
                  for (final cv in ((x.data['conditionalValues'] as Map?) ?? {}).entries)
                    _valueLine(cv.key, cv.value, _tagColor(conds[cv.key]?['tagColor'])),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _valueLine(String label, dynamic v, Color color) {
    final m = (v as Map?) ?? {};
    final txt = m['useInAppDefault'] == true ? '(valor de la app)' : '${m['value'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          margin: const EdgeInsets.only(top: 5, right: 8),
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: 96, child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 12.5))),
        Expanded(
          child: Text(txt, maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
        ),
      ]),
    );
  }

  Widget _conditionsTab() {
    final cs = _conditions;
    if (cs.isEmpty) return const EmptyView('Sin condiciones.', icon: Icons.rule_rounded);
    return ListView(padding: const EdgeInsets.only(top: 12, bottom: 40), children: [
      for (final c in cs)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 10, height: 10,
                    decoration: BoxDecoration(color: _tagColor(c['tagColor']), shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 8),
              SelectableText('${c['expression']}',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: C.muted)),
            ]),
          ),
        ),
    ]);
  }
}

class _ParamEditor extends StatefulWidget {
  const _ParamEditor({required this.param, required this.conditions, required this.onSave, this.onDelete});
  final _Param? param;
  final List<Map<String, dynamic>> conditions;
  final void Function(String key, Map<String, dynamic> data) onSave;
  final VoidCallback? onDelete;

  @override
  State<_ParamEditor> createState() => _ParamEditorState();
}

class _ParamEditorState extends State<_ParamEditor> {
  late final Map<String, dynamic> d = widget.param?.data ?? {};
  late final _key = TextEditingController(text: widget.param?.key);
  late final _desc = TextEditingController(text: d['description'] as String?);
  late final _def = TextEditingController(text: '${(d['defaultValue'] as Map?)?['value'] ?? ''}');
  late bool _inApp = (d['defaultValue'] as Map?)?['useInAppDefault'] == true;
  late String _type = (d['valueType'] as String?) ?? 'STRING';
  late final Map<String, TextEditingController> _cond = {
    for (final c in widget.conditions)
      c['name'] as String: TextEditingController(
          text: '${((d['conditionalValues'] as Map?)?[c['name']] as Map?)?['value'] ?? ''}'),
  };

  void _save() {
    final key = _key.text.trim();
    if (key.isEmpty) {
      toast(context, 'Falta el nombre del parámetro');
      return;
    }
    final cv = <String, dynamic>{};
    for (final e in _cond.entries) {
      final old = (d['conditionalValues'] as Map?)?[e.key] as Map?;
      if (e.value.text.isNotEmpty) {
        cv[e.key] = {'value': e.value.text};
      } else if (old?['useInAppDefault'] == true) {
        cv[e.key] = old;
      }
    }
    widget.onSave(key, {
      ...d,
      'defaultValue': _inApp ? {'useInAppDefault': true} : {'value': _def.text},
      'valueType': _type,
      if (_desc.text.trim().isNotEmpty) 'description': _desc.text.trim() else 'description': null,
      'conditionalValues': cv.isEmpty ? null : cv,
    }..removeWhere((k, v) => v == null));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.param == null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(isNew ? 'Nuevo parámetro' : widget.param!.key, style: display(22, weight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (isNew) ...[
            TextField(controller: _key, decoration: const InputDecoration(labelText: 'Nombre')),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 8, children: [
            for (final t in _types)
              ChoiceChip(label: Text(_typeLabels[t]!), selected: _type == t, onSelected: (_) => setState(() => _type = t)),
          ]),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Usar el valor por defecto de la app'),
            value: _inApp,
            onChanged: (v) => setState(() => _inApp = v),
          ),
          if (!_inApp)
            TextField(
              controller: _def,
              minLines: 1,
              maxLines: _type == 'JSON' ? 8 : 3,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(labelText: 'Valor por defecto'),
            ),
          for (final e in _cond.entries) ...[
            const SizedBox(height: 12),
            TextField(
              controller: e.value,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(labelText: 'Si "${e.key}"', helperText: 'Vacío = sin valor para esta condición'),
            ),
          ],
          const SizedBox(height: 12),
          TextField(controller: _desc, decoration: const InputDecoration(labelText: 'Descripción (opcional)')),
          const SizedBox(height: 20),
          Row(children: [
            if (widget.onDelete != null)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: C.danger),
                onPressed: () {
                  widget.onDelete!();
                  Navigator.pop(context, true);
                },
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Eliminar'),
              ),
            const Spacer(),
            FilledButton(onPressed: _save, child: const Text('Aplicar')),
          ]),
          const SizedBox(height: 6),
          const Text('Los cambios no se aplican hasta que pulses "Publicar".',
              style: TextStyle(color: C.muted, fontSize: 12), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

class _VersionsTab extends StatelessWidget {
  const _VersionsTab({required this.project, required this.onRolledBack});
  final String project;
  final VoidCallback onRolledBack;

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<Map<String, dynamic>>>(
      load: () => listRcVersions(project),
      builder: (context, vs, reload) {
        if (vs.isEmpty) return const EmptyView('Sin versiones.', icon: Icons.history_rounded);
        return ListView.builder(
          padding: const EdgeInsets.only(top: 12, bottom: 40),
          itemCount: vs.length,
          itemBuilder: (context, i) {
            final v = vs[i];
            final current = i == 0;
            return Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: (current ? Svc.remoteConfig.color : C.surface3).withValues(alpha: current ? 0.18 : 1),
                  child: Text('${v['versionNumber']}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: current ? Svc.remoteConfig.color : C.text)),
                ),
                title: Row(children: [
                  Text(fmtDate(parseIso(v['updateTime']))),
                  const SizedBox(width: 8),
                  if (current) Pill('actual', color: Svc.remoteConfig.color),
                  if (v['updateType'] == 'ROLLBACK') const Pill('rollback', color: C.flame),
                ]),
                subtitle: Text([
                  if (v['updateUser']?['email'] != null) '${v['updateUser']['email']}',
                  if (v['updateOrigin'] != null) '${v['updateOrigin']}'.replaceAll('_', ' ').toLowerCase(),
                  if (v['description'] != null) '${v['description']}',
                ].join(' · ')),
                trailing: current
                    ? null
                    : IconButton(
                        tooltip: 'Volver a esta versión',
                        icon: const Icon(Icons.restore_rounded),
                        onPressed: () async {
                          if (!await confirm(context, 'Volver a la versión ${v['versionNumber']}',
                              'Se publicará de nuevo esa configuración.', ok: 'Restaurar', danger: false)) {
                            return;
                          }
                          if (!context.mounted) return;
                          final ok = await runAction(context, () => rollbackRc(project, '${v['versionNumber']}'),
                              done: 'Versión restaurada');
                          if (ok) {
                            reload();
                            onRolledBack();
                          }
                        },
                      ),
              ),
            );
          },
        );
      },
    );
  }
}
