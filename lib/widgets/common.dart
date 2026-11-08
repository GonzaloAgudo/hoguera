import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/auth.dart';
import '../theme.dart';

/// Carga un Future y muestra cargando / error / contenido, con "tirar para recargar".
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;

  @override
  State<AsyncView<T>> createState() => AsyncViewState<T>();
}

class AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = widget.load();

  void reload() => setState(() => _future = widget.load());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
        }
        if (snap.hasError) return ErrorView(error: snap.error!, onRetry: reload);
        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: widget.builder(context, snap.data as T, reload),
        );
      },
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final msg = friendlyError(error);
    final notEnabled = msg.startsWith('Este servicio no está activado');
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: (notEnabled ? C.muted : C.danger).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Icon(notEnabled ? Icons.power_off_rounded : Icons.local_fire_department_rounded,
                size: 36, color: notEnabled ? C.muted : C.danger),
          ),
          const SizedBox(height: 18),
          Text(notEnabled ? 'Servicio no activado' : 'Algo se ha quemado',
              style: display(22, weight: FontWeight.w600)),
          const SizedBox(height: 10),
          SelectableText(msg, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, height: 1.4)),
          const SizedBox(height: 20),
          if (onRetry != null)
            OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
        ]),
      ),
    );
  }
}

String friendlyError(Object e) {
  final s = e.toString();
  if (e is NotSignedInException) return s;
  if (s.contains('has not been used in project') || s.contains('is disabled')) {
    return 'Este servicio no está activado en el proyecto.\n\n$s';
  }
  if (s.contains('SocketException') || s.contains('Failed host lookup')) {
    return 'Sin conexión a internet.';
  }
  return s;
}

Future<bool> confirm(BuildContext context, String title, String body,
    {String ok = 'Confirmar', bool danger = true}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: C.danger, foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Ejecuta una acción mostrando el error si falla. Devuelve true si fue bien.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? done}) async {
  try {
    await action();
    if (context.mounted && done != null) toast(context, done);
    return true;
  } catch (e) {
    if (context.mounted) toast(context, friendlyError(e));
    return false;
  }
}

void copy(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  toast(context, 'Copiado');
}

final _fmt = DateFormat('dd/MM/yyyy HH:mm');

String fmtDate(DateTime? d) => d == null ? '—' : _fmt.format(d.toLocal());

DateTime? parseIso(dynamic s) => s == null ? null : DateTime.tryParse('$s');

DateTime? parseMillis(dynamic s) {
  final n = int.tryParse('${s ?? ''}');
  return n == null ? null : DateTime.fromMillisecondsSinceEpoch(n);
}

String ago(DateTime? d) {
  if (d == null) return '—';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'ahora';
  if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'hace ${diff.inHours} h';
  if (diff.inDays < 30) return 'hace ${diff.inDays} d';
  return fmtDate(d);
}

String fmtBytes(dynamic v) {
  final n = int.tryParse('${v ?? 0}') ?? 0;
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
  if (n < 1024 * 1024 * 1024) return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(n / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

class EmptyView extends StatelessWidget {
  const EmptyView(this.text, {super.key, this.icon = Icons.inbox_rounded});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ListView(children: [
        const SizedBox(height: 110),
        Center(
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: C.surface2, borderRadius: BorderRadius.circular(26)),
            child: Icon(icon, size: 34, color: C.muted),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, height: 1.4)),
        ),
      ]);
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? C.flame;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.28)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11.5, color: c, fontWeight: FontWeight.w700, letterSpacing: 0.1)),
    );
  }
}
