import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

class RtdbRoot extends StatelessWidget {
  const RtdbRoot({super.key, required this.project});
  final String project;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const SvcTitle(Svc.rtdb, title: 'Realtime Database')),
      body: AsyncView<List<Map<String, dynamic>>>(
        load: () => listRtdbInstances(project),
        builder: (context, list, _) {
          if (list.isEmpty) {
            return const EmptyView('Este proyecto no tiene Realtime Database.', icon: Icons.account_tree_rounded);
          }
          return ListView(padding: const EdgeInsets.only(top: 8), children: [
            for (final i in list)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                  leading: const SvcBadge(Svc.rtdb),
                  title: Text((i['name'] as String).split('/').last,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${i['databaseUrl']}\n${(i['name'] as String).split('/')[3]} · '
                      '${i['type'] == 'DEFAULT_DATABASE' ? 'por defecto' : 'adicional'}'),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => RtdbNode(base: i['databaseUrl'], path: '')),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

String _fmtValue(dynamic v) => v is String ? '"$v"' : jsonEncode(v);

Color _valueColor(dynamic v) => switch (v) {
      String() => const Color(0xFF9BE15D),
      num() => const Color(0xFF5B9DFF),
      bool() => const Color(0xFFFF6FA8),
      null => C.muted,
      _ => C.text,
    };

/// Un nodo del árbol: lista sus hijos (lectura superficial) o muestra su valor.
class RtdbNode extends StatefulWidget {
  const RtdbNode({super.key, required this.base, required this.path});
  final String base;
  final String path;

  @override
  State<RtdbNode> createState() => _RtdbNodeState();
}

class _RtdbNodeState extends State<RtdbNode> {
  final _key = GlobalKey<AsyncViewState<dynamic>>();

  String get _name => widget.path.isEmpty ? '/' : widget.path.split('/').last;
  String _child(String k) => widget.path.isEmpty ? k : '${widget.path}/$k';

  Future<void> _edit({String? childKey, dynamic current, bool isNew = false}) async {
    final keyCtrl = TextEditingController();
    final valCtrl = TextEditingController(
        text: current == null ? '' : const JsonEncoder.withIndent('  ').convert(current));
    final r = await showDialog<(String?, String)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isNew ? 'Añadir hijo' : 'Editar ${childKey ?? _name}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (isNew) ...[
              TextField(controller: keyCtrl, decoration: const InputDecoration(labelText: 'Clave')),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: valCtrl,
              minLines: 3,
              maxLines: 12,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: const InputDecoration(
                labelText: 'Valor (JSON)',
                helperText: 'Ej: "texto", 42, true, {"a": 1}',
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, (keyCtrl.text.trim(), valCtrl.text)), child: const Text('Guardar')),
        ],
      ),
    );
    if (r == null || !mounted) return;
    final (k, raw) = r;
    if (isNew && (k == null || k.isEmpty)) {
      toast(context, 'Falta la clave');
      return;
    }
    dynamic value;
    try {
      value = jsonDecode(raw.trim().isEmpty ? 'null' : raw);
    } catch (_) {
      // Si no es JSON válido, se guarda como texto.
      value = raw;
    }
    final path = isNew ? _child(k!) : (childKey == null ? widget.path : _child(childKey));
    final ok = await runAction(context, () => rtdbSet(widget.base, path, value), done: 'Guardado');
    if (ok) _key.currentState?.reload();
  }

  Future<void> _delete(String path) async {
    if (!await confirm(context, 'Borrar nodo', 'Se borrará "/$path" y todo lo que cuelga de él.', ok: 'Borrar')) {
      return;
    }
    if (!mounted) return;
    final ok = await runAction(context, () => rtdbDelete(widget.base, path), done: 'Borrado');
    if (!ok || !mounted) return;
    if (path == widget.path) {
      Navigator.pop(context);
    } else {
      _key.currentState?.reload();
    }
  }

  Future<void> _showJson() async {
    try {
      final v = await rtdbGet(widget.base, widget.path);
      final txt = const JsonEncoder.withIndent('  ').convert(v);
      if (!mounted) return;
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          builder: (_, ctrl) => ListView(controller: ctrl, padding: const EdgeInsets.all(20), children: [
            Row(children: [
              Text('/${widget.path}', style: display(18, weight: FontWeight.w600)),
              const Spacer(),
              IconButton(onPressed: () => copy(context, txt), icon: const Icon(Icons.copy_rounded)),
            ]),
            SelectableText(txt.length > 200000 ? '${txt.substring(0, 200000)}\n…(recortado)' : txt,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ]),
        ),
      );
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: SvcTitle(Svc.rtdb, title: _name, subtitle: '/${widget.path}'),
        actions: [
          IconButton(tooltip: 'Ver JSON', icon: const Icon(Icons.data_object_rounded), onPressed: _showJson),
          if (widget.path.isNotEmpty)
            IconButton(
              tooltip: 'Borrar nodo',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _delete(widget.path),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(isNew: true),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Añadir'),
      ),
      body: AsyncView<dynamic>(
        key: _key,
        load: () => rtdbShallow(widget.base, widget.path),
        builder: (context, data, _) {
          if (data == null) return const EmptyView('Nodo vacío.', icon: Icons.account_tree_rounded);
          if (data is! Map) {
            // Valor primitivo
            return ListView(padding: const EdgeInsets.only(top: 8), children: [
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('VALOR', style: TextStyle(fontSize: 11, letterSpacing: 1.4, color: C.muted)),
                  const SizedBox(height: 8),
                  SelectableText(_fmtValue(data),
                      style: TextStyle(fontFamily: 'monospace', fontSize: 16, color: _valueColor(data))),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => _edit(current: data),
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text('Editar valor'),
                  ),
                ]),
              ),
            ]);
          }
          final keys = data.keys.map((e) => '$e').toList()..sort();
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
            itemCount: keys.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return SectionLabel('${keys.length} hijos', padding: const EdgeInsets.fromLTRB(20, 4, 20, 8));
              }
              final k = keys[i - 1];
              final v = data[k];
              // En lectura superficial los objetos llegan como `true`.
              final maybeObject = v == true;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                child: Material(
                  color: C.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.line)),
                    leading: Icon(maybeObject ? Icons.folder_rounded : Icons.circle,
                        size: maybeObject ? 22 : 10, color: maybeObject ? Svc.rtdb.color : _valueColor(v)),
                    title: Text(k, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                    subtitle: maybeObject
                        ? null
                        : Text(_fmtValue(v),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: 'monospace', color: _valueColor(v))),
                    trailing: maybeObject
                        ? const Icon(Icons.chevron_right_rounded)
                        : IconButton(
                            icon: const Icon(Icons.edit_rounded, size: 20),
                            onPressed: () => _edit(childKey: k, current: v),
                          ),
                    onTap: maybeObject
                        ? () async {
                            await Navigator.push(context,
                                MaterialPageRoute(builder: (_) => RtdbNode(base: widget.base, path: _child(k))));
                            _key.currentState?.reload();
                          }
                        : () => _edit(childKey: k, current: v),
                    onLongPress: () => _delete(_child(k)),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
