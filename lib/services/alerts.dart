import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'auth.dart';
import 'firebase.dart';

const _task = 'hoguera.check';

@pragma('vm:entry-point')
void alertsDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Alerts.runChecks();
    } catch (_) {}
    return true;
  });
}

class AlertConfig {
  bool enabled = false;
  Set<String> projects = {};
  bool newUsers = true;
  bool fnErrors = true;
  bool recoveries = true;
  int spike = 10;
  bool digest = true;
  int minutes = 15;
}

class AlertEvent {
  AlertEvent(this.time, this.project, this.title, this.body);
  final DateTime time;
  final String project;
  final String title;
  final String body;

  Map<String, dynamic> toJson() =>
      {'t': time.toIso8601String(), 'p': project, 'ti': title, 'b': body};
  static AlertEvent fromJson(Map<String, dynamic> j) =>
      AlertEvent(DateTime.parse(j['t']), j['p'], j['ti'], j['b']);
}

class Alerts {
  static final _notif = FlutterLocalNotificationsPlugin();
  static bool _notifReady = false;

  static Future<void> init() async {
    await Workmanager().initialize(alertsDispatcher);
    await _initNotif();
  }

  static Future<void> _initNotif() async {
    if (_notifReady) return;
    await _notif.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    _notifReady = true;
  }

  static Future<bool> requestPermission() async {
    await _initNotif();
    final a = _notif.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await a?.requestNotificationsPermission() ?? true;
  }

  // ------------------------------------------------------------ configuración

  static Future<AlertConfig> load() async {
    final p = await SharedPreferences.getInstance();
    return AlertConfig()
      ..enabled = p.getBool('al.enabled') ?? false
      ..projects = (p.getStringList('al.projects') ?? []).toSet()
      ..newUsers = p.getBool('al.newUsers') ?? true
      ..fnErrors = p.getBool('al.fnErrors') ?? true
      ..recoveries = p.getBool('al.recoveries') ?? true
      ..spike = p.getInt('al.spike') ?? 10
      ..digest = p.getBool('al.digest') ?? true
      ..minutes = p.getInt('al.minutes') ?? 15;
  }

  static Future<void> save(AlertConfig c) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('al.enabled', c.enabled);
    await p.setStringList('al.projects', c.projects.toList());
    await p.setBool('al.newUsers', c.newUsers);
    await p.setBool('al.fnErrors', c.fnErrors);
    await p.setBool('al.recoveries', c.recoveries);
    await p.setInt('al.spike', c.spike);
    await p.setBool('al.digest', c.digest);
    await p.setInt('al.minutes', c.minutes);
    if (c.enabled && c.projects.isNotEmpty) {
      await Workmanager().registerPeriodicTask(
        _task,
        _task,
        frequency: Duration(minutes: c.minutes),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } else {
      await Workmanager().cancelByUniqueName(_task);
    }
  }

  static Future<List<AlertEvent>> history() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList('al.history') ?? [])
        .map((s) => AlertEvent.fromJson(jsonDecode(s)))
        .toList()
        .reversed
        .toList();
  }

  static Future<void> clearHistory() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('al.history');
  }

  static Future<DateTime?> lastRun() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('al.lastRun');
    return s == null ? null : DateTime.tryParse(s);
  }

  // ------------------------------------------------------------ comprobaciones

  /// Ejecuta todas las comprobaciones. Devuelve las alertas generadas.
  static Future<List<AlertEvent>> runChecks() async {
    final c = await load();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await _initNotif();
    final now = DateTime.now();
    final events = <AlertEvent>[];
    final lastRunStr = prefs.getString('al.lastRun');
    final since = lastRunStr == null
        ? now.subtract(Duration(minutes: c.minutes))
        : DateTime.parse(lastRunStr);

    final auth = AuthService.instance;
    await auth.init();
    final previous = auth.active;
    for (final key in c.projects) {
      // Las claves son "cuenta|proyecto" (las antiguas, sólo "proyecto").
      final i = key.indexOf('|');
      final p = i < 0 ? key : key.substring(i + 1);
      final account = i < 0 ? previous : key.substring(0, i);
      if (account == null) continue;
      auth.active = account;
      // Usuarios nuevos / picos de registro
      if (c.newUsers) {
        try {
          final key = 'al.lastUser.$p';
          final last = prefs.getInt(key);
          final users = await recentUsers(p, limit: 50);
          final newest = users.isEmpty ? 0 : int.tryParse('${users.first['createdAt']}') ?? 0;
          if (last != null) {
            final fresh = users.where((u) => (int.tryParse('${u['createdAt']}') ?? 0) > last).toList();
            if (fresh.length >= c.spike) {
              events.add(AlertEvent(now, p, '📈 Pico de registros en $p',
                  '${fresh.length}${fresh.length == 50 ? '+' : ''} usuarios nuevos desde la última comprobación'));
            } else if (fresh.isNotEmpty) {
              final who = fresh.map((u) => u['email'] ?? u['phoneNumber'] ?? 'anónimo').take(3).join(', ');
              events.add(AlertEvent(now, p,
                  '👤 ${fresh.length == 1 ? 'Nuevo usuario' : '${fresh.length} usuarios nuevos'} en $p', who));
            }
          }
          if (last == null || newest > last) await prefs.setInt(key, newest);
        } catch (_) {}
      }

      // Errores en funciones y recuperaciones
      if (c.fnErrors) {
        try {
          final errKey = 'al.failing.$p';
          final logs = await readLogs(
              p,
              '$allFunctionsFilter AND severity>=ERROR AND '
              'timestamp>"${since.toUtc().toIso8601String()}"',
              pageSize: 100);
          final failing = prefs.getBool(errKey) ?? false;
          if (logs.isNotEmpty) {
            final names = <String>{
              for (final e in logs)
                '${e['resource']?['labels']?['function_name'] ?? e['resource']?['labels']?['service_name'] ?? '?'}'
            };
            events.add(AlertEvent(now, p, '🔥 ${logs.length}${logs.length == 100 ? '+' : ''} errores en funciones de $p',
                '${names.take(4).join(', ')}: ${logText(logs.first)}'));
            await prefs.setBool(errKey, true);
          } else if (failing) {
            if (c.recoveries) {
              events.add(AlertEvent(now, p, '✅ Funciones recuperadas en $p', 'Sin errores desde la última comprobación'));
            }
            await prefs.setBool(errKey, false);
          }
        } catch (_) {}
      }
    }

    // Resumen semanal (lunes a partir de las 9:00)
    if (c.digest && c.projects.isNotEmpty && now.weekday == DateTime.monday && now.hour >= 9) {
      final week = '${now.year}-${now.month}-${now.day}';
      if (prefs.getString('al.digestDay') != week) {
        final lines = <String>[];
        for (final key in c.projects) {
          final i = key.indexOf('|');
          final p = i < 0 ? key : key.substring(i + 1);
          if (i >= 0) auth.active = key.substring(0, i);
          try {
            final weekAgo = now.subtract(const Duration(days: 7)).millisecondsSinceEpoch;
            final users = await recentUsers(p, limit: 500);
            final nu = users.where((u) => (int.tryParse('${u['createdAt']}') ?? 0) > weekAgo).length;
            final errs = await readLogs(
                p, '$allFunctionsFilter AND severity>=ERROR AND ${sinceFilter(const Duration(days: 7))}',
                pageSize: 1000);
            lines.add('$p: +$nu usuarios, ${errs.length} errores');
          } catch (_) {}
        }
        if (lines.isNotEmpty) events.add(AlertEvent(now, 'todos', '🗓️ Resumen semanal', lines.join('\n')));
        await prefs.setString('al.digestDay', week);
      }
    }

    auth.active = previous;
    await prefs.setString('al.lastRun', now.toIso8601String());
    if (events.isNotEmpty) {
      final hist = prefs.getStringList('al.history') ?? [];
      hist.addAll(events.map((e) => jsonEncode(e.toJson())));
      await prefs.setStringList('al.history', hist.length > 100 ? hist.sublist(hist.length - 100) : hist);
      var id = prefs.getInt('al.notifId') ?? 1;
      for (final e in events) {
        await _notif.show(
          id: id++,
          title: e.title,
          body: e.body,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails('alertas', 'Alertas de proyectos',
                channelDescription: 'Usuarios nuevos, errores de funciones y resúmenes',
                importance: Importance.high,
                priority: Priority.high,
                styleInformation: BigTextStyleInformation(e.body)),
          ),
        );
      }
      await prefs.setInt('al.notifId', id % 100000);
    }
    return events;
  }
}
