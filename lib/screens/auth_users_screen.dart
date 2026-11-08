import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'user_data_screen.dart';

class AuthUsersScreen extends StatefulWidget {
  const AuthUsersScreen({super.key, required this.project});
  final String project;

  @override
  State<AuthUsersScreen> createState() => _AuthUsersScreenState();
}

class _AuthUsersScreenState extends State<AuthUsersScreen> {
  final List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  Object? _error;
  int? _total;
  String _q = '';
  List<Map<String, dynamic>>? _searchResult;
  List<Map<String, dynamic>>? _everyone; // todos los usuarios, para filtrar al escribir

  String get p => widget.project;

  @override
  void initState() {
    super.initState();
    _reload();
    allUsers(p).then((u) {
      if (mounted) setState(() => _everyone = u);
    }, onError: (_) {});
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
      _searchResult = null;
    });
    userCount(p).then((c) => mounted ? setState(() => _total = c) : null).catchError((_) => null);
    try {
      final list = await recentUsers(p, limit: 200);
      _users
        ..clear()
        ..addAll(list);
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _search() async {
    final q = _q.trim();
    if (q.isEmpty) {
      setState(() => _searchResult = null);
      return;
    }
    // Primero filtra lo cargado; si no hay coincidencias busca exacto en el servidor.
    final local = _users.where((u) => _matches(u, q.toLowerCase())).toList();
    if (local.isNotEmpty) {
      setState(() => _searchResult = local);
      return;
    }
    setState(() => _loading = true);
    try {
      _searchResult = await searchUser(p, q);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _matches(Map<String, dynamic> u, String q) =>
      '${u['email'] ?? ''} ${u['displayName'] ?? ''} ${u['localId']} ${u['phoneNumber'] ?? ''}'
          .toLowerCase()
          .contains(q);

  @override
  Widget build(BuildContext context) {
    final list = _searchResult ?? _users;
    return Scaffold(
      appBar: AppBar(
        title: SvcTitle(Svc.auth, subtitle: _total == null ? 'Usuarios' : '$_total usuarios en total'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: TextField(
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Email, nombre, UID o teléfono',
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _searchResult != null
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() {
                        _q = '';
                        _searchResult = null;
                      }),
                    )
                  : null,
            ),
            onChanged: (v) {
              _q = v;
              final q = v.trim().toLowerCase();
              // Filtra al momento lo cargado; al pulsar buscar consulta el servidor.
              setState(() => _searchResult = q.isEmpty ? null : (_everyone ?? _users).where((u) => _matches(u, q)).toList());
            },
            onSubmitted: (_) => _search(),
          ),
        ),
        Expanded(
          child: _error != null
              ? ErrorView(error: _error!, onRetry: _reload)
              : _loading && list.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _reload,
                      child: list.isEmpty
                          ? const EmptyView('No hay usuarios.', icon: Icons.person_off_outlined)
                          : ListView.builder(
                              itemCount: list.length + 1,
                              itemBuilder: (context, i) {
                                if (i == list.length) {
                                  return Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Text(
                                      _searchResult != null
                                          ? '${list.length} resultados'
                                          : 'Mostrando los ${list.length} más recientes',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  );
                                }
                                return _UserTile(
                                  user: list[i],
                                  onTap: () async {
                                    final changed = await Navigator.push<bool>(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) => UserDetail(project: p, user: list[i])),
                                    );
                                    if (changed == true) _reload();
                                  },
                                );
                              },
                            ),
                    ),
        ),
      ]),
    );
  }
}

List<String> providersOf(Map<String, dynamic> u) {
  final ps = ((u['providerUserInfo'] as List?) ?? []).map((e) => '${e['providerId']}').toList();
  if (ps.isEmpty) return ['anónimo'];
  return ps;
}

IconData providerIcon(String p) => switch (p) {
      'password' => Icons.email_outlined,
      'google.com' => Icons.g_mobiledata,
      'phone' => Icons.phone,
      'apple.com' => Icons.apple,
      'anónimo' => Icons.person_outline,
      _ => Icons.key,
    };

class _UserTile extends StatelessWidget {
  const _UserTile({required this.user, required this.onTap});
  final Map<String, dynamic> user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = user['disabled'] == true;
    final title = user['email'] ?? user['phoneNumber'] ?? user['displayName'] ?? user['localId'];
    return ListTile(
      leading: CircleAvatar(
        backgroundImage: user['photoUrl'] != null ? NetworkImage(user['photoUrl']) : null,
        child: user['photoUrl'] == null ? Icon(providerIcon(providersOf(user).first)) : null,
      ),
      title: Text('$title',
          style: TextStyle(decoration: disabled ? TextDecoration.lineThrough : null)),
      subtitle: Text(
          '${providersOf(user).join(', ')} · creado ${ago(parseMillis(user['createdAt']))}'),
      trailing: disabled ? Pill('desactivado', color: Theme.of(context).colorScheme.error) : null,
      onTap: onTap,
    );
  }
}

class UserDetail extends StatefulWidget {
  const UserDetail({super.key, required this.project, required this.user});
  final String project;
  final Map<String, dynamic> user;

  @override
  State<UserDetail> createState() => _UserDetailState();
}

class _UserDetailState extends State<UserDetail> {
  late Map<String, dynamic> u = widget.user;
  bool _changed = false;

  String get uid => '${u['localId']}';

  Future<void> _toggleDisabled() async {
    final dis = u['disabled'] == true;
    if (!dis &&
        !await confirm(context, 'Desactivar usuario', 'No podrá iniciar sesión hasta que lo reactives.',
            ok: 'Desactivar')) {
      return;
    }
    if (!mounted) return;
    final ok = await runAction(context, () => setUserDisabled(widget.project, uid, !dis),
        done: dis ? 'Usuario reactivado' : 'Usuario desactivado');
    if (ok) {
      setState(() => u = {...u, 'disabled': !dis});
      _changed = true;
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Borrar usuario',
        'Se borrará ${u['email'] ?? uid} para siempre. No se puede deshacer.',
        ok: 'Borrar')) {
      return;
    }
    if (!mounted) return;
    final ok = await runAction(context, () => deleteUser(widget.project, uid), done: 'Usuario borrado');
    if (ok && mounted) Navigator.pop(context, true);
  }

  Future<void> _reset({required bool onlyLink}) async {
    final email = u['email'] as String?;
    if (email == null) return;
    try {
      final link = await passwordReset(widget.project, email, onlyLink: onlyLink);
      if (!mounted) return;
      if (onlyLink && link != null) {
        copy(context, link);
        toast(context, 'Enlace de restablecimiento copiado');
      } else {
        toast(context, 'Email de restablecimiento enviado a $email');
      }
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final disabled = u['disabled'] == true;
    final hasPassword = providersOf(u).contains('password');
    Widget row(String k, dynamic v) => v == null
        ? const SizedBox.shrink()
        : ListTile(
            dense: true,
            title: Text(k),
            subtitle: SelectableText('$v'),
            trailing: IconButton(icon: const Icon(Icons.copy, size: 18), onPressed: () => copy(context, '$v')),
          );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: SvcTitle(Svc.auth, title: '${u['email'] ?? u['phoneNumber'] ?? 'Usuario'}')),
        body: ListView(children: [
          const SizedBox(height: 8),
          Center(
            child: CircleAvatar(
              radius: 36,
              backgroundImage: u['photoUrl'] != null ? NetworkImage(u['photoUrl']) : null,
              child: u['photoUrl'] == null ? const Icon(Icons.person, size: 36) : null,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Wrap(spacing: 6, children: [
              for (final pr in providersOf(u)) Pill(pr),
              if (disabled) Pill('desactivado', color: Theme.of(context).colorScheme.error),
              if (u['emailVerified'] == true) const Pill('email verificado', color: C.ok),
            ]),
          ),
          row('UID', uid),
          row('Email', u['email']),
          row('Nombre', u['displayName']),
          row('Teléfono', u['phoneNumber']),
          row('Creado', fmtDate(parseMillis(u['createdAt']))),
          row('Último acceso', fmtDate(parseMillis(u['lastLoginAt']))),
          if (u['customAttributes'] != null) row('Claims personalizados', u['customAttributes']),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: FireButton(
              label: 'Ver sus datos en Firestore',
              icon: const Icon(Icons.person_search_rounded, color: C.onEmber),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PersonScreen(project: widget.project, uid: uid, email: (u['email'] as String?)?.toLowerCase()),
                ),
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(
                onPressed: _toggleDisabled,
                icon: Icon(disabled ? Icons.lock_open : Icons.block),
                label: Text(disabled ? 'Reactivar' : 'Desactivar'),
              ),
              if (hasPassword && u['email'] != null) ...[
                FilledButton.tonalIcon(
                  onPressed: () => _reset(onlyLink: false),
                  icon: const Icon(Icons.mark_email_read_outlined),
                  label: const Text('Enviar reset de contraseña'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _reset(onlyLink: true),
                  icon: const Icon(Icons.link),
                  label: const Text('Copiar enlace de reset'),
                ),
              ],
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: C.danger, foregroundColor: Colors.white),
                onPressed: _delete,
                icon: const Icon(Icons.delete_forever),
                label: const Text('Borrar usuario'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
