import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Permisos que pide la app. `cloud-platform` cubre casi todas las APIs de
/// Firebase / Google Cloud; Realtime Database exige además `firebase.database`.
const List<String> kScopes = <String>[
  'https://www.googleapis.com/auth/cloud-platform',
  'https://www.googleapis.com/auth/firebase.database',
  'https://www.googleapis.com/auth/userinfo.email',
  'openid',
];

/// Cliente web OAuth del proyecto hoguera-consola-gav (lo creó Firebase al
/// activar el proveedor Google). Credential Manager lo necesita para mostrar
/// el selector de cuentas al añadir una cuenta.
const kWebClientId = '851111838104-tjq4e2l3gbmju75as774eofopq054fcj.apps.googleusercontent.com';

class NotSignedInException implements Exception {
  NotSignedInException([this.email]);
  final String? email;

  @override
  String toString() =>
      'La sesión${email == null ? '' : ' de $email'} ha caducado o le faltan permisos: vuelve a iniciar sesión.';
}

class _Tok {
  _Tok(this.value) : time = DateTime.now();
  final String value;
  final DateTime time;
  bool get fresh => DateTime.now().difference(time).inMinutes < 45;
}

/// Gestiona varias cuentas de Google y sus tokens de acceso.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _kAccounts = 'auth.accounts';
  static const _kActive = 'auth.active';

  bool _initialized = false;
  final Map<String, _Tok> _tokens = {};
  List<String> accounts = [];

  /// Cuenta usada por defecto en las llamadas (la del proyecto abierto).
  String? active;

  String? get email => active;

  Future<void> init() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(serverClientId: kWebClientId);
    _initialized = true;
    final prefs = await SharedPreferences.getInstance();
    accounts = prefs.getStringList(_kAccounts) ?? [];
    final legacy = prefs.getString('auth.email');
    if (legacy != null && !accounts.contains(legacy)) accounts.add(legacy);
    active = prefs.getString(_kActive) ?? (accounts.isEmpty ? null : accounts.first);
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kAccounts, accounts);
    if (active != null) await prefs.setString(_kActive, active!);
    await prefs.remove('auth.email');
  }

  /// Añade una cuenta (o vuelve a autorizar una existente) mostrando el
  /// selector de cuentas de Google y la pantalla de permisos.
  Future<String> addAccount() async {
    await init();
    String? email;
    String? token;
    try {
      final acc = await GoogleSignIn.instance.authenticate();
      final auth = await acc.authorizationClient.authorizeScopes(kScopes);
      email = acc.email;
      token = auth.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) rethrow;
      // Si Credential Manager falla, pide sólo la autorización (cuenta por defecto).
      final auth = await GoogleSignIn.instance.authorizationClient.authorizeScopes(kScopes);
      token = auth.accessToken;
      email = await _fetchEmail(token);
    }
    email ??= 'cuenta-${accounts.length + 1}';
    _tokens[email] = _Tok(token);
    if (!accounts.contains(email)) accounts.add(email);
    active = email;
    await _persist();
    return email;
  }

  /// Token válido para [account] (o la activa) sin mostrar interfaz. Sirve
  /// también desde la tarea en segundo plano de las alertas.
  Future<String> token({String? account, bool forceRefresh = false}) async {
    await init();
    final email = account ?? active;
    if (email == null) throw NotSignedInException();
    final cached = _tokens[email];
    if (!forceRefresh && cached != null && cached.fresh) return cached.value;
    final data = await GoogleSignInPlatform.instance.clientAuthorizationTokensForScopes(
      ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: kScopes,
          userId: null,
          email: email.contains('@') ? email : null,
          promptIfUnauthorized: false,
        ),
      ),
    );
    if (data == null) throw NotSignedInException(email);
    _tokens[email] = _Tok(data.accessToken);
    return data.accessToken;
  }

  /// Recupera la sesión al abrir la app. Quita las cuentas que ya no valen.
  Future<bool> restore() async {
    await init();
    final ok = <String>[];
    for (final a in accounts) {
      try {
        await token(account: a, forceRefresh: true);
        ok.add(a);
      } catch (_) {}
    }
    if (ok.isEmpty) return false;
    if (!ok.contains(active)) active = ok.first;
    await _persist();
    return true;
  }

  Future<void> setActive(String email) async {
    if (active == email) return;
    active = email;
    await _persist();
  }

  Future<void> removeAccount(String email) async {
    final t = _tokens.remove(email)?.value;
    accounts.remove(email);
    if (active == email) active = accounts.isEmpty ? null : accounts.first;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kAccounts, accounts);
    if (active == null) {
      await prefs.remove(_kActive);
    } else {
      await prefs.setString(_kActive, active!);
    }
    if (t != null) {
      try {
        await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(accessToken: t);
        await http.post(Uri.parse('https://oauth2.googleapis.com/revoke'), body: {'token': t});
      } catch (_) {}
    }
  }

  Future<String?> _fetchEmail(String token) async {
    try {
      final r = await http.get(
        Uri.parse('https://www.googleapis.com/oauth2/v3/userinfo'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (r.statusCode == 200) {
        return (jsonDecode(r.body) as Map<String, dynamic>)['email'] as String?;
      }
    } catch (_) {}
    return null;
  }
}
