import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

class _FnData {
  _FnData(this.functions, this.errors);
  final List<Map<String, dynamic>> functions;

  /// Errores de las últimas 24 h por nombre corto de función (o servicio).
  final Map<String, int> errors;
}

class FunctionsScreen extends StatelessWidget {
  const FunctionsScreen({super.key, required this.project});
  final String project;

  Future<_FnData> _load() async {
    final fns = await listFunctions(project);
    final errors = <String, int>{};
    try {
      final logs = await readLogs(
          project, '$allFunctionsFilter AND severity>=ERROR AND ${sinceFilter(const Duration(hours: 24))}',
          pageSize: 1000);
      for (final e in logs) {
        final l = e['resource']?['labels'] ?? {};
        final k = '${l['function_name'] ?? l['service_name'] ?? ''}'.toLowerCase();
        errors[k] = (errors[k] ?? 0) + 1;
      }
    } catch (_) {}
    return _FnData(fns, errors);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const SvcTitle(Svc.functions, title: 'Cloud Functions'),
        actions: [
          IconButton(
            tooltip: 'Todos los logs',
            icon: const Icon(Icons.receipt_long),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LogsScreen(project: project, title: 'Todos los logs', filter: allFunctionsFilter),
              ),
            ),
          ),
        ],
      ),
      body: AsyncView<_FnData>(
        load: _load,
        builder: (context, data, _) {
          if (data.functions.isEmpty) {
            return const EmptyView('No hay funciones desplegadas.', icon: Icons.functions);
          }
          return ListView.builder(
            itemCount: data.functions.length,
            itemBuilder: (context, i) {
              final f = data.functions[i];
              final name = fnShortName(f);
              final service = (f['serviceConfig']?['service'] as String?)?.split('/').last ?? '';
              final errs = (data.errors[name.toLowerCase()] ?? 0) + (data.errors[service.toLowerCase()] ?? 0);
              final ok = f['state'] == 'ACTIVE';
              final gen = f['environment'] == 'GEN_1' ? '1ª gen' : '2ª gen';
              final trigger = f['eventTrigger'] != null
                  ? (f['eventTrigger']['eventType'] as String? ?? 'evento').split('.').last
                  : 'HTTP';
              return Card(
                child: ListTile(
                  leading: Icon(ok ? Icons.check_circle : Icons.error,
                      color: ok ? C.ok : C.danger),
                  title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${fnRegion(f)} · $gen · $trigger\n'
                      '${f['buildConfig']?['runtime'] ?? ''} · actualizada ${ago(parseIso(f['updateTime']))}'),
                  isThreeLine: true,
                  trailing: errs > 0
                      ? Pill('$errs err 24h', color: Theme.of(context).colorScheme.error)
                      : const Pill('0 err', color: C.ok),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => FunctionDetail(project: project, fn: f)),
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

class FunctionDetail extends StatelessWidget {
  const FunctionDetail({super.key, required this.project, required this.fn});
  final String project;
  final Map<String, dynamic> fn;

  @override
  Widget build(BuildContext context) {
    final sc = (fn['serviceConfig'] as Map?) ?? {};
    final url = fn['url'] ?? sc['uri'];
    Widget row(String k, dynamic v) => v == null || '$v'.isEmpty
        ? const SizedBox.shrink()
        : ListTile(
            dense: true,
            title: Text(k),
            subtitle: SelectableText('$v'),
            onLongPress: () => copy(context, '$v'),
          );
    return Scaffold(
      appBar: AppBar(title: SvcTitle(Svc.functions, title: fnShortName(fn), subtitle: fnRegion(fn))),
      body: ListView(children: [
        row('Estado', fn['state']),
        row('Región', fnRegion(fn)),
        row('Generación', fn['environment']),
        row('Runtime', fn['buildConfig']?['runtime']),
        row('Punto de entrada', fn['buildConfig']?['entryPoint']),
        row('URL', url),
        row('Trigger', fn['eventTrigger']?['eventType']),
        row('Memoria', sc['availableMemory']),
        row('Timeout', sc['timeoutSeconds'] == null ? null : '${sc['timeoutSeconds']} s'),
        row('Instancias', 'mín ${sc['minInstanceCount'] ?? 0} · máx ${sc['maxInstanceCount'] ?? '—'}'),
        row('Actualizada', fmtDate(parseIso(fn['updateTime']))),
        if (fn['stateMessages'] != null) row('Mensajes', fn['stateMessages']),
        const Divider(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              icon: const Icon(Icons.receipt_long),
              label: const Text('Ver logs'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LogsScreen(project: project, title: fnShortName(fn), filter: fnLogFilter(fn)),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.bug_report),
              label: const Text('Solo errores'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LogsScreen(
                    project: project,
                    title: '${fnShortName(fn)} · errores',
                    filter: fnLogFilter(fn),
                    onlyErrors: true,
                  ),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class LogsScreen extends StatefulWidget {
  const LogsScreen({
    super.key,
    required this.project,
    required this.title,
    required this.filter,
    this.onlyErrors = false,
  });
  final String project;
  final String title;
  final String filter;
  final bool onlyErrors;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  late bool _errors = widget.onlyErrors;
  Duration _range = const Duration(hours: 24);
  final _key = GlobalKey<AsyncViewState<List<Map<String, dynamic>>>>();

  Future<List<Map<String, dynamic>>> _load() => readLogs(
        widget.project,
        '${widget.filter} AND ${sinceFilter(_range)}${_errors ? ' AND severity>=ERROR' : ''}',
        pageSize: 200,
      );

  Color _sevColor(BuildContext c, String? s) => switch (s) {
        'ERROR' || 'CRITICAL' || 'ALERT' || 'EMERGENCY' => Theme.of(c).colorScheme.error,
        'WARNING' => C.flame,
        'INFO' || 'NOTICE' => const Color(0xFF5B9DFF),
        _ => Theme.of(c).colorScheme.outline,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: SvcTitle(Svc.functions, title: widget.title, subtitle: 'Logs')),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(children: [
            FilterChip(
              label: const Text('Solo errores'),
              selected: _errors,
              onSelected: (v) {
                setState(() => _errors = v);
                _key.currentState?.reload();
              },
            ),
            const SizedBox(width: 8),
            for (final r in const [Duration(hours: 1), Duration(hours: 24), Duration(days: 7)]) ...[
              ChoiceChip(
                label: Text(r.inHours < 24 ? '1 h' : (r.inDays == 1 ? '24 h' : '7 días')),
                selected: _range == r,
                onSelected: (_) {
                  setState(() => _range = r);
                  _key.currentState?.reload();
                },
              ),
              const SizedBox(width: 6),
            ],
          ]),
        ),
        Expanded(
          child: AsyncView<List<Map<String, dynamic>>>(
            key: _key,
            load: _load,
            builder: (context, logs, _) {
              if (logs.isEmpty) return const EmptyView('Sin logs en este periodo.', icon: Icons.receipt_long);
              return ListView.separated(
                itemCount: logs.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final e = logs[i];
                  final sev = e['severity'] as String?;
                  final text = logText(e);
                  final fn = e['resource']?['labels']?['function_name'] ??
                      e['resource']?['labels']?['service_name'] ??
                      '';
                  return ListTile(
                    dense: true,
                    leading: Container(width: 4, height: 36, color: _sevColor(context, sev)),
                    minLeadingWidth: 4,
                    title: Text(text,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    subtitle: Text('${fmtDate(parseIso(e['timestamp']))} · ${sev ?? 'DEFAULT'} · $fn'),
                    onTap: () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => DraggableScrollableSheet(
                        expand: false,
                        initialChildSize: 0.6,
                        builder: (_, ctrl) => ListView(controller: ctrl, padding: const EdgeInsets.all(16), children: [
                          Text('${sev ?? 'DEFAULT'} · ${fmtDate(parseIso(e['timestamp']))}',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          SelectableText(text, style: const TextStyle(fontFamily: 'monospace')),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => copy(context, text),
                            icon: const Icon(Icons.copy),
                            label: const Text('Copiar'),
                          ),
                        ]),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
