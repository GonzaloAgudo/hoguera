import 'package:flutter/material.dart';

import '../services/alerts.dart';
import '../services/auth.dart';
import '../services/firebase.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  AlertConfig? _c;
  List<FbProject>? _projects;
  List<AlertEvent> _history = [];
  DateTime? _lastRun;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await Alerts.load();
    final h = await Alerts.history();
    final lr = await Alerts.lastRun();
    if (mounted) {
      setState(() {
        _c = c;
        _history = h;
        _lastRun = lr;
      });
    }
    try {
      final ps = <FbProject>[];
      for (final a in AuthService.instance.accounts) {
        try {
          ps.addAll(await listProjects(a));
        } catch (_) {}
      }
      if (mounted) setState(() => _projects = ps);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
  }

  Future<void> _save() async {
    await Alerts.save(_c!);
    setState(() {});
  }

  Future<void> _checkNow() async {
    setState(() => _checking = true);
    try {
      final ev = await Alerts.runChecks();
      if (mounted) toast(context, ev.isEmpty ? 'Todo en orden, sin alertas nuevas' : '${ev.length} alerta(s) nuevas');
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    final h = await Alerts.history();
    final lr = await Alerts.lastRun();
    if (mounted) {
      setState(() {
        _checking = false;
        _history = h;
        _lastRun = lr;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(title: const Row(children: [FireIcon(Icons.notifications_active_rounded), SizedBox(width: 10), Text('Alertas')])),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        SwitchListTile(
          title: const Text('Activar alertas', style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(_lastRun == null ? 'Nunca comprobado' : 'Última comprobación: ${ago(_lastRun)}'),
          value: c.enabled,
          onChanged: (v) async {
            if (v) await Alerts.requestPermission();
            c.enabled = v;
            await _save();
          },
        ),
        ListTile(
          title: const Text('Comprobar cada'),
          trailing: DropdownButton<int>(
            value: c.minutes,
            items: const [15, 30, 60, 180]
                .map((m) => DropdownMenuItem(value: m, child: Text(m < 60 ? '$m min' : '${m ~/ 60} h')))
                .toList(),
            onChanged: (v) {
              c.minutes = v!;
              _save();
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Android decide el momento exacto (mínimo 15 min) y puede retrasarlo con ahorro de batería. '
            'En Xiaomi, activa "Inicio automático" y quita la restricción de batería a Hoguera para que funcione bien.',
            style: TextStyle(fontSize: 12),
          ),
        ),
        const Divider(),
        CheckboxListTile(
          title: const Text('Usuarios nuevos'),
          value: c.newUsers,
          onChanged: (v) {
            c.newUsers = v!;
            _save();
          },
        ),
        ListTile(
          enabled: c.newUsers,
          title: const Text('Avisar de pico de registros a partir de'),
          trailing: DropdownButton<int>(
            value: c.spike,
            items: const [3, 5, 10, 25, 50]
                .map((n) => DropdownMenuItem(value: n, child: Text('$n usuarios')))
                .toList(),
            onChanged: c.newUsers
                ? (v) {
                    c.spike = v!;
                    _save();
                  }
                : null,
          ),
        ),
        CheckboxListTile(
          title: const Text('Errores en Cloud Functions'),
          value: c.fnErrors,
          onChanged: (v) {
            c.fnErrors = v!;
            _save();
          },
        ),
        CheckboxListTile(
          title: const Text('Aviso cuando se recuperan'),
          value: c.recoveries,
          onChanged: c.fnErrors
              ? (v) {
                  c.recoveries = v!;
                  _save();
                }
              : null,
        ),
        CheckboxListTile(
          title: const Text('Resumen semanal (lunes)'),
          value: c.digest,
          onChanged: (v) {
            c.digest = v!;
            _save();
          },
        ),
        const Divider(),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('Proyectos vigilados', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        if (_projects == null) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
        for (final p in _projects ?? <FbProject>[])
          CheckboxListTile(
            dense: true,
            secondary: Monogram(p.name, size: 34),
            title: Text(p.name),
            subtitle: Text(AuthService.instance.accounts.length > 1 ? '${p.id} · ${p.account}' : p.id),
            value: c.projects.contains('${p.account}|${p.id}') || c.projects.contains(p.id),
            onChanged: (v) {
              c.projects.remove(p.id);
              v! ? c.projects.add('${p.account}|${p.id}') : c.projects.remove('${p.account}|${p.id}');
              _save();
            },
          ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.tonalIcon(
            onPressed: _checking || c.projects.isEmpty ? null : _checkNow,
            icon: _checking
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
            label: const Text('Comprobar ahora'),
          ),
        ),
        Row(children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Historial', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          const Spacer(),
          if (_history.isNotEmpty)
            TextButton(
              onPressed: () async {
                await Alerts.clearHistory();
                setState(() => _history = []);
              },
              child: const Text('Borrar'),
            ),
        ]),
        if (_history.isEmpty) const ListTile(title: Text('Sin alertas todavía.')),
        for (final e in _history)
          ListTile(
            dense: true,
            title: Text(e.title),
            subtitle: Text('${e.body}\n${fmtDate(e.time)}'),
            isThreeLine: true,
          ),
      ]),
    );
  }
}
