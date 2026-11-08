import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth.dart';
import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'alerts_screen.dart';
import 'login_screen.dart';
import 'project_home.dart';

class _AccResult {
  _AccResult(this.account, this.projects, this.error);
  final String account;
  final List<FbProject> projects;
  final Object? error;
}

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  List<_AccResult>? _data;
  String _filter = '';
  Set<String> _favs = {};

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _favs = (p.getStringList('favs') ?? []).toSet());
    });
    _load();
  }

  Future<void> _load() async {
    final accs = List<String>.from(AuthService.instance.accounts);
    final res = await Future.wait(accs.map((a) async {
      try {
        return _AccResult(a, await listProjects(a), null);
      } catch (e) {
        return _AccResult(a, const [], e);
      }
    }));
    if (mounted) setState(() => _data = res);
  }

  String _key(FbProject p) => '${p.account}|${p.id}';

  Future<void> _toggleFav(FbProject p) async {
    final k = _key(p);
    setState(() => _favs.contains(k) ? _favs.remove(k) : _favs.add(k));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('favs', _favs.toList());
  }

  void _open(FbProject p) {
    AuthService.instance.setActive(p.account);
    Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectHome(project: p)));
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 7) return 'Buenas noches';
    if (h < 14) return 'Buenos días';
    if (h < 21) return 'Buenas tardes';
    return 'Buenas noches';
  }

  Future<void> _accountsSheet() async {
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final auth = AuthService.instance;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text('Cuentas de Google', style: display(22, weight: FontWeight.w600)),
              ),
              for (final a in auth.accounts)
                ListTile(
                  leading: Monogram(a, size: 38),
                  title: Text(a, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${_data?.firstWhere((r) => r.account == a, orElse: () => _AccResult(a, const [], null)).projects.length ?? 0} proyectos'),
                  trailing: IconButton(
                    tooltip: 'Quitar cuenta',
                    icon: const Icon(Icons.logout_rounded),
                    onPressed: () async {
                      if (!await confirm(ctx, 'Quitar cuenta', '¿Quitar $a de Hoguera?', ok: 'Quitar')) return;
                      await auth.removeAccount(a);
                      if (!mounted) return;
                      if (auth.accounts.isEmpty) {
                        Navigator.of(context).pushAndRemoveUntil(
                            MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
                        return;
                      }
                      setSheet(() {});
                      _load();
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('Añadir otra cuenta'),
                  onPressed: () async {
                    try {
                      await auth.addAccount();
                      setSheet(() {});
                      setState(() => _data = null);
                      _load();
                    } catch (e) {
                      if (ctx.mounted && !e.toString().contains('canceled')) toast(ctx, friendlyError(e));
                    }
                  },
                ),
              ),
            ]),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final all = data?.expand((r) => r.projects).toList() ?? [];
    bool match(FbProject p) =>
        _filter.isEmpty || p.name.toLowerCase().contains(_filter) || p.id.toLowerCase().contains(_filter);
    final favs = all.where((p) => _favs.contains(_key(p)) && match(p)).toList();
    final multi = AuthService.instance.accounts.length > 1;

    return Scaffold(
      body: EmberBackground(
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const FireIcon(Icons.local_fire_department_rounded, size: 18),
                          const SizedBox(width: 6),
                          Text(_greeting, style: const TextStyle(color: C.muted, fontWeight: FontWeight.w500)),
                        ]),
                        const SizedBox(height: 4),
                        Text('Tus proyectos', style: display(34, spacing: -1.2)),
                        const SizedBox(height: 2),
                        Text(
                          data == null
                              ? 'Cargando…'
                              : '${all.length} proyectos · ${data.length} ${data.length == 1 ? 'cuenta' : 'cuentas'}',
                          style: const TextStyle(color: C.muted),
                        ),
                      ]),
                    ),
                    _RoundButton(
                      icon: Icons.notifications_none_rounded,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _accountsSheet,
                      child: Monogram(AuthService.instance.active ?? '?', size: 44),
                    ),
                  ]),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded, color: C.muted),
                    hintText: 'Buscar proyecto',
                  ),
                  onChanged: (v) => setState(() => _filter = v.toLowerCase()),
                ),
              ),
            ),
            if (data == null)
              const SliverFillRemaining(child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)))
            else ...[
              if (favs.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SectionLabel('Favoritos')),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 142,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: favs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, i) => _FavCard(project: favs[i], onTap: () => _open(favs[i])),
                    ),
                  ),
                ),
              ],
              for (final r in data) ...[
                SliverToBoxAdapter(child: SectionLabel(multi ? r.account : 'Todos')),
                if (r.error != null)
                  SliverToBoxAdapter(
                    child: Panel(
                      color: C.danger.withValues(alpha: 0.08),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(friendlyError(r.error!), style: const TextStyle(color: C.danger)),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () async {
                            try {
                              await AuthService.instance.addAccount();
                              _load();
                            } catch (_) {}
                          },
                          child: const Text('Volver a iniciar sesión'),
                        ),
                      ]),
                    ),
                  ),
                SliverList.builder(
                  itemCount: r.projects.where(match).length,
                  itemBuilder: (_, i) {
                    final p = r.projects.where(match).elementAt(i);
                    return _ProjectRow(
                      project: p,
                      fav: _favs.contains(_key(p)),
                      onFav: () => _toggleFav(p),
                      onTap: () => _open(p),
                    );
                  },
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 40)),
            ],
          ]),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface2,
        shape: const CircleBorder(side: BorderSide(color: C.line)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 22)),
        ),
      );
}

class _FavCard extends StatelessWidget {
  const _FavCard({required this.project, required this.onTap});
  final FbProject project;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            width: 168,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: C.ember.withValues(alpha: 0.25)),
              gradient: LinearGradient(
                colors: [C.ember.withValues(alpha: 0.14), Colors.transparent],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Monogram(project.name, size: 40),
                const Spacer(),
                const Icon(Icons.star_rounded, color: C.flame, size: 20),
              ]),
              const Spacer(),
              Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: display(16, weight: FontWeight.w600, spacing: -0.2)),
              Text(project.id, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: C.muted, fontSize: 12)),
            ]),
          ),
        ),
      );
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({required this.project, required this.fav, required this.onFav, required this.onTap});
  final FbProject project;
  final bool fav;
  final VoidCallback onFav;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Material(
          color: C.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: C.line),
              ),
              child: Row(children: [
                Monogram(project.name, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(project.name, style: display(17, weight: FontWeight.w600, spacing: -0.2),
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(project.id, style: const TextStyle(color: C.muted, fontSize: 12.5),
                        overflow: TextOverflow.ellipsis),
                  ]),
                ),
                IconButton(
                  onPressed: onFav,
                  icon: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: fav ? C.flame : C.muted.withValues(alpha: 0.6)),
                ),
              ]),
            ),
          ),
        ),
      );
}
