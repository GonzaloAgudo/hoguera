import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'auth.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;

  @override
  String toString() {
    if (status == 403) return 'Sin permiso (403): $message';
    if (status == 404) return 'No encontrado (404): $message';
    return 'Error $status: $message';
  }
}

/// Respuesta con cabeceras (para ETag de Remote Config).
class RawResponse {
  RawResponse(this.json, this.headers);
  final dynamic json;
  final Map<String, String> headers;
}

/// Cliente HTTP mínimo para las APIs REST de Google con el token del usuario.
class Api {
  Api._();
  static final Api instance = Api._();

  final http.Client _client = http.Client();

  Future<Map<String, String>> headers({String? project, String? contentType, String? account}) async {
    final t = await AuthService.instance.token(account: account);
    return {
      'Authorization': 'Bearer $t',
      'x-goog-user-project': ?project,
      'Content-Type': contentType ?? 'application/json',
    };
  }

  Future<dynamic> get(String url, {String? project, Map<String, String>? query, String? account}) async =>
      (await send('GET', url, project: project, query: query, account: account)).json;

  Future<dynamic> post(String url, {String? project, Object? body, Map<String, String>? query}) async =>
      (await send('POST', url, project: project, body: body, query: query)).json;

  Future<dynamic> patch(String url, {String? project, Object? body, Map<String, String>? query}) async =>
      (await send('PATCH', url, project: project, body: body, query: query)).json;

  Future<dynamic> put(String url, {String? project, Object? body, Map<String, String>? query, Map<String, String>? extra}) async =>
      (await send('PUT', url, project: project, body: body, query: query, extra: extra)).json;

  Future<dynamic> delete(String url, {String? project}) async => (await send('DELETE', url, project: project)).json;

  Future<Uint8List> getBytes(String url, {String? project}) async {
    final r = await _client.get(Uri.parse(url), headers: await headers(project: project));
    if (r.statusCode >= 300) throw ApiException(r.statusCode, _msg(r.body));
    return r.bodyBytes;
  }

  Future<dynamic> postBytes(String url, Uint8List bytes,
      {String? project, required String contentType, Map<String, String>? query}) async {
    var uri = Uri.parse(url);
    if (query != null) uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    final r = await _client.post(uri,
        headers: await headers(project: project, contentType: contentType), body: bytes);
    if (r.statusCode >= 300) throw ApiException(r.statusCode, _msg(r.body));
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }

  Future<RawResponse> send(String method, String url,
      {String? project,
      Object? body,
      Map<String, String>? query,
      Map<String, String>? extra,
      String? account,
      bool retried = false}) async {
    var uri = Uri.parse(url);
    if (query != null) uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    final req = http.Request(method, uri)
      ..headers.addAll(await headers(project: project, account: account))
      ..headers.addAll(extra ?? {});
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await _client.send(req));
    if (res.statusCode == 401 && !retried) {
      await AuthService.instance.token(account: account, forceRefresh: true);
      return send(method, url, project: project, body: body, query: query, extra: extra, account: account, retried: true);
    }
    if (res.statusCode >= 300) {
      final m = _msg(res.body);
      // Si no se puede facturar la cuota al proyecto destino, reintenta sin la cabecera.
      if (project != null &&
          !retried &&
          (m.contains('USER_PROJECT_DENIED') || m.contains('serviceusage.services.use'))) {
        return send(method, url, body: body, query: query, extra: extra, account: account, retried: true);
      }
      throw ApiException(res.statusCode, m);
    }
    return RawResponse(res.body.isEmpty ? null : jsonDecode(res.body), res.headers);
  }

  String _msg(String body) {
    try {
      final j = jsonDecode(body);
      final e = j['error'];
      if (e is Map) return '${e['message'] ?? e['status'] ?? body}';
      if (e is String) return '${j['error_description'] ?? e}';
    } catch (_) {}
    return body.length > 300 ? body.substring(0, 300) : body;
  }
}
