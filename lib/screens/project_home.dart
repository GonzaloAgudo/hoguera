import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth.dart';
import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/ui.dart';
import 'appcheck_screen.dart';
import 'auth_users_screen.dart';
import 'extensions_screen.dart';
import 'firestore_screens.dart';
import 'functions_screen.dart';
import 'hosting_screen.dart';
import 'remote_config_screen.dart';
import 'rtdb_screen.dart';
import 'storage_screen.dart';
import 'user_data_screen.dart';

class ProjectHome extends StatefulWidget {
  const ProjectHome({super.key, required this.project});
  final FbProject project;

  @override
  State<ProjectHome> createState() => _ProjectHomeState();
}

class _ProjectHomeState extends State<ProjectHome> {
  String get p => widget.project.id;

  int? _users;
  int? _functions;
  int? _errors24h;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    AuthService.instance.setActive(widget.project.account);
    _loadStats();
  }

  Future<void> _loadStats() async {
    setState(() => _loading = true);
    Future<void> safe(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {}
    }

    await Future.wait([
      safe(() async => _users = await userCount(p)),
      safe(() async => _functions = (await listFunctions(p)).length),
      safe(() async => _errors24h = (await readLogs(
              p, '$allFunctionsFilter AND severity>=ERROR AND ${sinceFilter(const Duration(hours: 24))}',
              pageSize: 1000))
          .length),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  void _go(Widget w) {
    AuthService.instance.setActive(widget.project.account);
    Navigator.push(context, MaterialPageRoute(builder: (_) => w));
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <(Svc, String, Widget Function())>[
      (Svc.firestore, 'Colecciones, documentos y consultas', () => FirestoreRoot(project: p)),
      (Svc.auth, 'Usuarios, bloqueos y contraseñas', () => AuthUsersScreen(project: p)),
      (Svc.functions, 'Funciones, logs y errores', () => FunctionsScreen(project: p)),
      (Svc.storage, 'Archivos, subidas y vistas previas', () => StorageScreen(project: p)),
      (Svc.hosting, 'Despliegues, canales y rollback', () => HostingScreen(project: p)),
      (Svc.rtdb, 'Árbol JSON en tiempo real', () => RtdbRoot(project: p)),
      (Svc.remoteConfig, 'Parámetros, condiciones y versiones', () => RemoteConfigScreen(project: p)),
      (Svc.appCheck, 'Protección de tus servicios', () => AppCheckScreen(project: p)),
      (Svc.extensions, 'Extensiones instaladas', () => ExtensionsScreen(project: p)),
    ];
    final errs = _errors24h ?? 0;
    return Scaffold(
      body: EmberBackground(
        intensity: 0.8,
        child: RefreshIndicator(
          onRefresh: _loadStats,
          child: CustomScrollView(slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: C.bg.withValues(alpha: 0.85),
              title: Text(widget.project.name),
              actions: [
                IconButton(
                  tooltip: 'Abrir en la consola web',
                  icon: const Icon(Icons.open_in_new_rounded),
                  onPressed: () => launchUrl(Uri.parse('https://console.firebase.google.com/project/$p/overview'),
                      mode: LaunchMode.externalApplication),
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Row(children: [
                  Monogram(widget.project.name, size: 64),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.project.name, style: display(26, spacing: -0.8), maxLines: 2,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(p, style: const TextStyle(color: C.muted, fontFamily: 'monospace', fontSize: 12.5)),
                      if (AuthService.instance.accounts.length > 1)
                        Text(widget.project.account, style: const TextStyle(color: C.muted, fontSize: 12)),
                    ]),
                  ),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                child: Row(children: [
                  StatTile(label: 'Usuarios', value: _users == null ? '—' : _fmt(_users!),
                      color: Svc.auth.color, loading: _loading),
                  const SizedBox(width: 10),
                  StatTile(label: 'Funciones', value: _functions == null ? '—' : '$_functions',
                      color: Svc.functions.color, loading: _loading),
                  const SizedBox(width: 10),
                  StatTile(label: 'Errores 24 h', value: _errors24h == null ? '—' : _fmt(errs),
                      color: errs > 0 ? C.danger : C.ok, loading: _loading),
                ]),
              ),
            ),
            SliverToBoxAdapter(child: PersonSearchBar(project: p)),
            const SliverToBoxAdapter(child: SectionLabel('Servicios')),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.08,
                ),
                itemCount: tiles.length,
                itemBuilder: (_, i) {
                  final (svc, sub, build) = tiles[i];
                  return ServiceTile(svc: svc, subtitle: sub, onTap: () => _go(build()));
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  String _fmt(int n) => n >= 10000 ? '${(n / 1000).toStringAsFixed(n >= 100000 ? 0 : 1)}k' : '$n';
}
