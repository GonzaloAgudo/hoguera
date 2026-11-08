import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

String siteId(Map<String, dynamic> s) => (s['name'] as String).split('/').last;

class HostingScreen extends StatelessWidget {
  const HostingScreen({super.key, required this.project});
  final String project;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const SvcTitle(Svc.hosting)),
      body: AsyncView<List<Map<String, dynamic>>>(
        load: () => listSites(project),
        builder: (context, sites, _) {
          if (sites.isEmpty) return const EmptyView('Este proyecto no tiene sitios de Hosting.', icon: Icons.public_off);
          return ListView(children: [
            for (final s in sites)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.public),
                  title: Text(siteId(s)),
                  subtitle: Text('${s['defaultUrl'] ?? ''}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => SiteScreen(project: project, site: s)),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _SiteData {
  _SiteData(this.releases, this.channels);
  final List<Map<String, dynamic>> releases;
  final List<Map<String, dynamic>> channels;
}

class SiteScreen extends StatefulWidget {
  const SiteScreen({super.key, required this.project, required this.site});
  final String project;
  final Map<String, dynamic> site;

  @override
  State<SiteScreen> createState() => _SiteScreenState();
}

class _SiteScreenState extends State<SiteScreen> {
  final _key = GlobalKey<AsyncViewState<_SiteData>>();
  String get id => siteId(widget.site);

  Future<_SiteData> _load() async {
    final r = await Future.wait([
      listReleases(widget.project, id),
      listChannels(widget.project, id).catchError((_) => <Map<String, dynamic>>[]),
    ]);
    return _SiteData(r[0], r[1]);
  }

  Future<void> _rollback(Map<String, dynamic> rel) async {
    final v = rel['version']?['name'] as String?;
    if (v == null) return;
    if (!await confirm(context, 'Restaurar versión',
        'Se volverá a publicar esta versión en el canal live de $id (del ${fmtDate(parseIso(rel['releaseTime']))}).',
        ok: 'Restaurar', danger: false)) {
      return;
    }
    if (!mounted) return;
    final ok = await runAction(context, () => rollbackTo(widget.project, id, v), done: 'Versión restaurada');
    if (ok) _key.currentState?.reload();
  }

  void _open(String? url) {
    if (url != null) launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: SvcTitle(Svc.hosting, title: id),
        actions: [
          IconButton(
            tooltip: 'Abrir web',
            icon: const Icon(Icons.open_in_browser),
            onPressed: () => _open(widget.site['defaultUrl']),
          ),
        ],
      ),
      body: AsyncView<_SiteData>(
        key: _key,
        load: _load,
        builder: (context, data, _) {
          final cs = Theme.of(context).colorScheme;
          final previews = data.channels.where((c) => !(c['name'] as String).endsWith('/live')).toList();
          return ListView(children: [
            if (previews.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('Canales de vista previa', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              for (final c in previews)
                ListTile(
                  leading: const Icon(Icons.alt_route),
                  title: Text((c['name'] as String).split('/').last),
                  subtitle: Text(
                      '${c['url'] ?? ''}\n${c['expireTime'] != null ? 'Caduca ${fmtDate(parseIso(c['expireTime']))}' : 'Sin caducidad'}'),
                  isThreeLine: true,
                  onTap: () => _open(c['url']),
                ),
              const Divider(),
            ],
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Historial de despliegues (live)', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (data.releases.isEmpty) const ListTile(title: Text('Sin despliegues.')),
            for (var i = 0; i < data.releases.length; i++)
              () {
                final r = data.releases[i];
                final current = i == 0;
                final type = r['type'] as String? ?? '';
                final files = r['version']?['fileCount'];
                final who = r['releaseUser']?['email'] ?? '';
                return ListTile(
                  leading: Icon(
                    type == 'ROLLBACK'
                        ? Icons.history
                        : type == 'SITE_DISABLE'
                            ? Icons.block
                            : Icons.rocket_launch_outlined,
                    color: current ? cs.primary : null,
                  ),
                  title: Row(children: [
                    Text(fmtDate(parseIso(r['releaseTime']))),
                    const SizedBox(width: 8),
                    if (current) const Pill('actual'),
                    if (type == 'ROLLBACK') const Pill('rollback', color: C.flame),
                  ]),
                  subtitle: Text([
                    if (r['message'] != null) '${r['message']}',
                    if (files != null) '$files archivos',
                    if (who.isNotEmpty) who,
                  ].join(' · ')),
                  trailing: current || r['version'] == null
                      ? null
                      : IconButton(
                          tooltip: 'Restaurar esta versión',
                          icon: const Icon(Icons.restore),
                          onPressed: () => _rollback(r),
                        ),
                );
              }(),
          ]);
        },
      ),
    );
  }
}
