import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

(String, Color) _state(Map<String, dynamic> i) {
  final fatal = i['runtimeData']?['fatalError'];
  if (fatal != null) return ('error', C.danger);
  return switch (i['state']) {
    'ACTIVE' => ('activa', C.ok),
    'DEPLOYING' => ('desplegando', C.flame),
    'UNINSTALLING' => ('desinstalando', C.flame),
    'ERRORED' => ('error', C.danger),
    'PAUSED' => ('pausada', C.muted),
    _ => ('${i['state'] ?? '—'}'.toLowerCase(), C.muted),
  };
}

class ExtensionsScreen extends StatelessWidget {
  const ExtensionsScreen({super.key, required this.project});
  final String project;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const SvcTitle(Svc.extensions)),
      body: AsyncView<List<Map<String, dynamic>>>(
        load: () => listExtensions(project),
        builder: (context, list, _) {
          if (list.isEmpty) return const EmptyView('No hay extensiones instaladas.', icon: Icons.extension_off_rounded);
          return ListView(padding: const EdgeInsets.only(top: 8, bottom: 40), children: [
            for (final i in list)
              () {
                final (label, color) = _state(i);
                final ref = i['config']?['extensionRef'] ?? i['config']?['source']?['spec']?['name'] ?? '';
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                    leading: const SvcBadge(Svc.extensions),
                    title: Text((i['name'] as String).split('/').last, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('$ref · v${i['config']?['extensionVersion'] ?? i['config']?['source']?['spec']?['version'] ?? '?'}'),
                    trailing: Pill(label, color: color),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => _ExtensionDetail(instance: i)),
                    ),
                  ),
                );
              }(),
          ]);
        },
      ),
    );
  }
}

class _ExtensionDetail extends StatelessWidget {
  const _ExtensionDetail({required this.instance});
  final Map<String, dynamic> instance;

  @override
  Widget build(BuildContext context) {
    final cfg = (instance['config'] as Map?)?.cast<String, dynamic>() ?? {};
    final params = (cfg['params'] as Map?)?.cast<String, dynamic>() ?? {};
    final spec = (cfg['source']?['spec'] as Map?)?.cast<String, dynamic>() ?? {};
    final (label, color) = _state(instance);
    final fatal = instance['runtimeData']?['fatalError']?['errorMessage'];
    final processing = instance['runtimeData']?['processingState'];
    return Scaffold(
      appBar: AppBar(title: SvcTitle(Svc.extensions, title: (instance['name'] as String).split('/').last)),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${spec['displayName'] ?? cfg['extensionRef'] ?? ''}', style: display(19, weight: FontWeight.w600))),
              Pill(label, color: color),
            ]),
            if (spec['description'] != null) ...[
              const SizedBox(height: 8),
              Text('${spec['description']}', style: const TextStyle(color: C.muted, height: 1.4)),
            ],
            const SizedBox(height: 8),
            KV('Referencia', '${cfg['extensionRef'] ?? ''}'),
            KV('Versión', '${cfg['extensionVersion'] ?? spec['version'] ?? ''}'),
            KV('Creada', fmtDate(parseIso(instance['createTime']))),
            KV('Actualizada', fmtDate(parseIso(instance['updateTime']))),
            if (processing != null) KV('Procesado', '${processing['state']} ${processing['detailMessage'] ?? ''}'),
          ]),
        ),
        if (fatal != null)
          Panel(
            color: C.danger.withValues(alpha: 0.08),
            child: SelectableText('$fatal', style: const TextStyle(color: C.danger)),
          ),
        if (params.isNotEmpty) ...[
          const SectionLabel('Parámetros'),
          Panel(
            child: Column(children: [
              for (final e in params.entries) KV(e.key, '${e.value}', mono: true, onTap: () => copy(context, '${e.value}')),
            ]),
          ),
        ],
      ]),
    );
  }
}
