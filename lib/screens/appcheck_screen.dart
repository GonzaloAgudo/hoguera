import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

const _svcNames = {
  'firestore.googleapis.com': ('Cloud Firestore', Svc.firestore),
  'firebasestorage.googleapis.com': ('Cloud Storage', Svc.storage),
  'firebasedatabase.googleapis.com': ('Realtime Database', Svc.rtdb),
  'identitytoolkit.googleapis.com': ('Authentication', Svc.auth),
  'oauth2.googleapis.com': ('Authentication (OAuth)', Svc.auth),
};

class _AcData {
  _AcData(this.services, this.apps);
  final List<Map<String, dynamic>> services;
  final List<(Map<String, dynamic>, List<String>)> apps;
}

class AppCheckScreen extends StatelessWidget {
  const AppCheckScreen({super.key, required this.project});
  final String project;

  Future<_AcData> _load() async {
    final services = await listAppCheckServices(project);
    final apps = await listApps(project).catchError((_) => <Map<String, dynamic>>[]);
    final att = await Future.wait(apps.map((a) => appAttestation(project, a)));
    return _AcData(services, [for (var i = 0; i < apps.length; i++) (apps[i], att[i])]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const SvcTitle(Svc.appCheck)),
      body: AsyncView<_AcData>(
        load: _load,
        builder: (context, data, reload) => ListView(padding: const EdgeInsets.only(bottom: 40), children: [
          const SectionLabel('Servicios protegidos'),
          if (data.services.isEmpty) const ListTile(title: Text('Sin servicios configurables.')),
          for (final s in data.services) _ServiceRow(project: project, service: s, onChanged: reload),
          const SectionLabel('Apps registradas'),
          if (data.apps.isEmpty) const ListTile(title: Text('Este proyecto no tiene apps registradas.')),
          for (final (app, providers) in data.apps)
            Card(
              child: ListTile(
                leading: Icon(
                  switch (app['platform']) {
                    'ANDROID' => Icons.android_rounded,
                    'IOS' => Icons.phone_iphone_rounded,
                    _ => Icons.language_rounded,
                  },
                  color: providers.isEmpty ? C.muted : Svc.appCheck.color,
                ),
                title: Text('${app['displayName'] ?? app['appId']}'),
                subtitle: Text(providers.isEmpty ? 'Sin proveedor de atestación' : providers.join(' · ')),
                trailing: providers.isEmpty
                    ? const Pill('sin registrar', color: C.muted)
                    : Pill('registrada', color: Svc.appCheck.color),
              ),
            ),
        ]),
      ),
    );
  }
}

class _ServiceRow extends StatefulWidget {
  const _ServiceRow({required this.project, required this.service, required this.onChanged});
  final String project;
  final Map<String, dynamic> service;
  final VoidCallback onChanged;

  @override
  State<_ServiceRow> createState() => _ServiceRowState();
}

class _ServiceRowState extends State<_ServiceRow> {
  late String _mode = widget.service['enforcementMode'] as String? ?? 'OFF';
  bool _busy = false;

  Future<void> _toggle(bool enforce) async {
    final id = (widget.service['name'] as String).split('/').last;
    final label = _svcNames[id]?.$1 ?? id;
    if (enforce &&
        !await confirm(context, 'Aplicar App Check en $label',
            'Las peticiones sin un token válido de App Check serán RECHAZADAS. '
            'Si tus apps aún no envían tokens, dejarán de funcionar.',
            ok: 'Aplicar')) {
      return;
    }
    setState(() => _busy = true);
    if (!mounted) return;
    final mode = enforce ? 'ENFORCED' : 'UNENFORCED';
    final ok = await runAction(context, () => setEnforcement(widget.project, widget.service['name'], mode),
        done: enforce ? 'App Check aplicado' : 'App Check sin aplicar (solo métricas)');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _mode = mode;
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = (widget.service['name'] as String).split('/').last;
    final (label, svc) = _svcNames[id] ?? (id, Svc.appCheck);
    final enforced = _mode == 'ENFORCED';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(children: [
          SvcBadge(svc, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              enforced
                  ? Pill('aplicado', color: Svc.appCheck.color)
                  : Pill(_mode == 'UNENFORCED' ? 'solo métricas' : 'desactivado', color: C.muted),
            ]),
          ),
          _busy
              ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              : Switch(value: enforced, onChanged: _toggle),
        ]),
      ),
    );
  }
}
