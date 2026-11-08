import 'dart:typed_data';

import 'api.dart';

final _api = Api.instance;

class FbProject {
  FbProject(this.id, this.name, this.number, this.account);
  final String id;
  final String name;
  final String number;

  /// Cuenta de Google con la que se ve este proyecto.
  final String account;
}

// ---------------------------------------------------------------- Proyectos

Future<List<FbProject>> listProjects(String account) async {
  final out = <FbProject>[];
  String? page;
  do {
    final j = await _api.get('https://firebase.googleapis.com/v1beta1/projects',
        account: account, query: {'pageSize': '100', 'pageToken': ?page});
    for (final p in (j['results'] as List? ?? [])) {
      if (p['state'] == 'DELETED') continue;
      out.add(FbProject(p['projectId'], p['displayName'] ?? p['projectId'], '${p['projectNumber']}', account));
    }
    page = j['nextPageToken'];
  } while (page != null && page.isNotEmpty);
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

// ---------------------------------------------------------------- Firestore

const _fs = 'https://firestore.googleapis.com/v1';

Future<List<String>> listDatabases(String p) async {
  final j = await _api.get('$_fs/projects/$p/databases', project: p);
  final dbs = (j['databases'] as List? ?? [])
      .map((d) => (d['name'] as String).split('/').last)
      .toList();
  dbs.sort((a, b) => a == '(default)' ? -1 : b == '(default)' ? 1 : a.compareTo(b));
  return dbs;
}

String docsRoot(String p, String db) => 'projects/$p/databases/$db/documents';

/// Colecciones raíz (parent == null) o subcolecciones de un documento.
Future<List<String>> listCollectionIds(String p, String db, {String? docPath}) async {
  final parent = docPath == null ? docsRoot(p, db) : '${docsRoot(p, db)}/$docPath';
  final out = <String>[];
  String? page;
  do {
    final j = await _api.post('$_fs/$parent:listCollectionIds',
        project: p, body: {'pageSize': 300, 'pageToken': ?page});
    out.addAll(((j?['collectionIds'] as List?) ?? []).cast<String>());
    page = j?['nextPageToken'];
  } while (page != null && page.isNotEmpty);
  out.sort();
  return out;
}

class DocPage {
  DocPage(this.docs, this.next);
  final List<Map<String, dynamic>> docs;
  final String? next;
}

Future<DocPage> listDocuments(String p, String db, String collectionPath,
    {String? pageToken, int pageSize = 30}) async {
  final j = await _api.get('$_fs/${docsRoot(p, db)}/$collectionPath', project: p, query: {
    'pageSize': '$pageSize',
    'showMissing': 'true',
    'pageToken': ?pageToken,
  });
  return DocPage(((j?['documents'] as List?) ?? []).cast<Map<String, dynamic>>(),
      j?['nextPageToken']);
}

/// Consulta con un filtro simple y orden opcional.
Future<List<Map<String, dynamic>>> queryDocuments(String p, String db, String collectionPath,
    {required String field,
    required String op,
    required Map<String, dynamic> value,
    String? orderBy,
    bool desc = false,
    int limit = 50}) async {
  final parts = collectionPath.split('/');
  final collectionId = parts.last;
  final parentPath = parts.length > 1 ? '/${parts.sublist(0, parts.length - 1).join('/')}' : '';
  final unary = op == 'IS_NULL' || op == 'IS_NOT_NULL';
  final j = await _api.post('$_fs/${docsRoot(p, db)}$parentPath:runQuery', project: p, body: {
    'structuredQuery': {
      'from': [
        {'collectionId': collectionId}
      ],
      'where': unary
          ? {
              'unaryFilter': {
                'field': {'fieldPath': field},
                'op': op
              }
            }
          : {
              'fieldFilter': {
                'field': {'fieldPath': field},
                'op': op,
                'value': value
              }
            },
      if (orderBy != null && orderBy.isNotEmpty)
        'orderBy': [
          {
            'field': {'fieldPath': orderBy},
            'direction': desc ? 'DESCENDING' : 'ASCENDING'
          }
        ],
      'limit': limit,
    }
  });
  return (j as List)
      .where((e) => e['document'] != null)
      .map((e) => (e['document'] as Map).cast<String, dynamic>())
      .toList();
}

/// Una condición de consulta de Firestore.
class QFilter {
  QFilter(this.field, this.op, this.value);
  final String field;
  final String op;
  final Map<String, dynamic>? value;

  Map<String, dynamic> toJson() {
    final f = {'fieldPath': quoteFieldPath(field)};
    if (op == 'IS_NULL' || op == 'IS_NOT_NULL') {
      return {
        'unaryFilter': {'field': f, 'op': op}
      };
    }
    return {
      'fieldFilter': {'field': f, 'op': op, 'value': value}
    };
  }
}

/// Pone entre comillas invertidas los segmentos con caracteres especiales.
String quoteFieldPath(String path) => path
    .split('.')
    .map((s) => RegExp(r'^[A-Za-z_][A-Za-z_0-9]*$').hasMatch(s) ? s : '`${s.replaceAll('`', r'\`')}`')
    .join('.');

/// Consulta con varias condiciones (Y) y orden opcional.
Future<List<Map<String, dynamic>>> runQuery(String p, String db, String collectionPath,
    {List<QFilter> filters = const [], String? orderBy, bool desc = false, int limit = 100}) async {
  final parts = collectionPath.split('/');
  final parentPath = parts.length > 1 ? '/${parts.sublist(0, parts.length - 1).join('/')}' : '';
  final where = filters.isEmpty
      ? null
      : filters.length == 1
          ? filters.first.toJson()
          : {
              'compositeFilter': {'op': 'AND', 'filters': filters.map((f) => f.toJson()).toList()}
            };
  final j = await _api.post('$_fs/${docsRoot(p, db)}$parentPath:runQuery', project: p, body: {
    'structuredQuery': {
      'from': [
        {'collectionId': parts.last}
      ],
      'where': ?where,
      if (orderBy != null && orderBy.isNotEmpty)
        'orderBy': [
          {
            'field': {'fieldPath': quoteFieldPath(orderBy)},
            'direction': desc ? 'DESCENDING' : 'ASCENDING'
          }
        ],
      'limit': limit,
    }
  });
  return (j as List)
      .where((e) => e['document'] != null)
      .map((e) => (e['document'] as Map).cast<String, dynamic>())
      .toList();
}

Future<int?> countDocuments(String p, String db, String collectionPath) async {
  final parts = collectionPath.split('/');
  final parentPath = parts.length > 1 ? '/${parts.sublist(0, parts.length - 1).join('/')}' : '';
  final j = await _api.post('$_fs/${docsRoot(p, db)}$parentPath:runAggregationQuery',
      project: p,
      body: {
        'structuredAggregationQuery': {
          'structuredQuery': {
            'from': [
              {'collectionId': parts.last}
            ]
          },
          'aggregations': [
            {'alias': 'n', 'count': {}}
          ]
        }
      });
  final v = (j as List).first['result']?['aggregateFields']?['n']?['integerValue'];
  return v == null ? null : int.tryParse('$v');
}

Future<Map<String, dynamic>> getDocument(String p, String db, String docPath) async =>
    (await _api.get('$_fs/${docsRoot(p, db)}/$docPath', project: p) as Map).cast<String, dynamic>();

/// Sobrescribe todos los campos del documento (crea si no existe).
Future<void> saveDocument(String p, String db, String docPath, Map<String, dynamic> fields) =>
    _api.patch('$_fs/${docsRoot(p, db)}/$docPath', project: p, body: {'fields': fields});

Future<Map<String, dynamic>> createDocument(
    String p, String db, String collectionPath, String? id, Map<String, dynamic> fields) async {
  final j = await _api.post('$_fs/${docsRoot(p, db)}/$collectionPath',
      project: p,
      query: {if (id != null && id.isNotEmpty) 'documentId': id},
      body: {'fields': fields});
  return (j as Map).cast<String, dynamic>();
}

Future<void> deleteDocument(String p, String db, String docPath) =>
    _api.delete('$_fs/${docsRoot(p, db)}/$docPath', project: p);

/// Ruta relativa (colección/doc/...) a partir del nombre completo.
String relPath(String fullName) {
  final i = fullName.indexOf('/documents/');
  return i < 0 ? fullName : fullName.substring(i + 11);
}

// ---------------------------------------------------------------- Authentication

const _it = 'https://identitytoolkit.googleapis.com/v1';

class UserPage {
  UserPage(this.users, this.next);
  final List<Map<String, dynamic>> users;
  final String? next;
}

Future<UserPage> listUsers(String p, {String? pageToken, int max = 100}) async {
  final j = await _api.get('$_it/projects/$p/accounts:batchGet', project: p, query: {
    'maxResults': '$max',
    'nextPageToken': ?pageToken,
  });
  return UserPage(((j?['users'] as List?) ?? []).cast<Map<String, dynamic>>(), j?['nextPageToken']);
}

/// Usuarios más recientes primero.
Future<List<Map<String, dynamic>>> recentUsers(String p, {int limit = 50}) async {
  final j = await _api.post('$_it/projects/$p/accounts:query', project: p, body: {
    'returnUserInfo': true,
    'limit': '$limit',
    'sortBy': 'CREATED_AT',
    'order': 'DESC',
  });
  return ((j?['userInfo'] as List?) ?? []).cast<Map<String, dynamic>>();
}

Future<int?> userCount(String p) async {
  final j = await _api.post('$_it/projects/$p/accounts:query',
      project: p, body: {'returnUserInfo': false});
  final c = j?['recordsCount'];
  return c == null ? null : int.tryParse('$c');
}

/// Busca por email, teléfono o UID exactos.
Future<List<Map<String, dynamic>>> searchUser(String p, String q) async {
  final t = q.trim();
  final Map<String, dynamic> expr = t.contains('@')
      ? {'email': t}
      : t.startsWith('+')
          ? {'phoneNumber': t}
          : {'userId': t};
  final j = await _api.post('$_it/projects/$p/accounts:query', project: p, body: {
    'returnUserInfo': true,
    'expression': [expr],
  });
  return ((j?['userInfo'] as List?) ?? []).cast<Map<String, dynamic>>();
}

Future<void> setUserDisabled(String p, String uid, bool disabled) => _api.post(
    '$_it/projects/$p/accounts:update',
    project: p,
    body: {'localId': uid, 'disableUser': disabled});

Future<void> deleteUser(String p, String uid) =>
    _api.post('$_it/projects/$p/accounts:delete', project: p, body: {'localId': uid});

/// Envía el email de restablecer contraseña. Si [onlyLink] devuelve el enlace sin enviar.
Future<String?> passwordReset(String p, String email, {bool onlyLink = false}) async {
  final j = await _api.post('$_it/projects/$p/accounts:sendOobCode', project: p, body: {
    'requestType': 'PASSWORD_RESET',
    'email': email,
    if (onlyLink) 'returnOobLink': true,
  });
  return j?['oobLink'];
}

// ---------------------------------------------------------------- Cloud Functions

Future<List<Map<String, dynamic>>> listFunctions(String p) async {
  final out = <Map<String, dynamic>>[];
  String? page;
  do {
    final j = await _api.get('https://cloudfunctions.googleapis.com/v2/projects/$p/locations/-/functions',
        project: p, query: {'pageSize': '200', 'pageToken': ?page});
    out.addAll(((j?['functions'] as List?) ?? []).cast<Map<String, dynamic>>());
    page = j?['nextPageToken'];
  } while (page != null && page.isNotEmpty);
  out.sort((a, b) => fnShortName(a).compareTo(fnShortName(b)));
  return out;
}

String fnShortName(Map<String, dynamic> f) => (f['name'] as String).split('/').last;
String fnRegion(Map<String, dynamic> f) => (f['name'] as String).split('/')[3];

/// Filtro de Cloud Logging para una función (1ª o 2ª generación).
String fnLogFilter(Map<String, dynamic> f) {
  final name = fnShortName(f);
  final service = (f['serviceConfig']?['service'] as String?)?.split('/').last ?? name.toLowerCase();
  return '((resource.type="cloud_function" AND resource.labels.function_name="$name") OR '
      '(resource.type="cloud_run_revision" AND resource.labels.service_name="$service"))';
}

const allFunctionsFilter = '(resource.type="cloud_function" OR resource.type="cloud_run_revision")';

Future<List<Map<String, dynamic>>> readLogs(String p, String filter, {int pageSize = 100}) async {
  final j = await _api.post('https://logging.googleapis.com/v2/entries:list', project: p, body: {
    'resourceNames': ['projects/$p'],
    'filter': filter,
    'orderBy': 'timestamp desc',
    'pageSize': pageSize,
  });
  return ((j?['entries'] as List?) ?? []).cast<Map<String, dynamic>>();
}

String sinceFilter(Duration d) =>
    'timestamp>="${DateTime.now().toUtc().subtract(d).toIso8601String()}"';

String logText(Map<String, dynamic> e) {
  if (e['textPayload'] != null) return '${e['textPayload']}';
  final j = e['jsonPayload'];
  if (j is Map) return '${j['message'] ?? j['msg'] ?? j}';
  final pp = e['protoPayload'];
  if (pp is Map) return '${pp['status']?['message'] ?? pp['methodName'] ?? pp['@type']}';
  final h = e['httpRequest'];
  if (h is Map) return '${h['requestMethod']} ${h['status']} ${h['requestUrl']}';
  return '';
}

// ---------------------------------------------------------------- Cloud Storage

const _gcs = 'https://storage.googleapis.com/storage/v1';

Future<List<String>> listBuckets(String p) async {
  final j = await _api.get('$_gcs/b', project: p, query: {'project': p});
  final out = ((j?['items'] as List?) ?? []).map((b) => b['name'] as String).toList();
  // Pon primero el bucket por defecto de Firebase.
  out.sort((a, b) {
    int score(String s) => s.endsWith('.firebasestorage.app') || s.endsWith('.appspot.com') ? 0 : 1;
    final c = score(a).compareTo(score(b));
    return c != 0 ? c : a.compareTo(b);
  });
  return out;
}

class ObjPage {
  ObjPage(this.folders, this.files, this.next);
  final List<String> folders;
  final List<Map<String, dynamic>> files;
  final String? next;
}

Future<ObjPage> listObjects(String p, String bucket, String prefix, {String? pageToken}) async {
  final j = await _api.get('$_gcs/b/$bucket/o', project: p, query: {
    'delimiter': '/',
    'prefix': prefix,
    'maxResults': '200',
    'pageToken': ?pageToken,
  });
  final files = ((j?['items'] as List?) ?? [])
      .cast<Map<String, dynamic>>()
      .where((o) => o['name'] != prefix) // marcador de carpeta
      .toList();
  return ObjPage(((j?['prefixes'] as List?) ?? []).cast<String>(), files, j?['nextPageToken']);
}

String objUrl(String bucket, String name) => '$_gcs/b/$bucket/o/${Uri.encodeComponent(name)}';

Future<Uint8List> downloadObject(String p, String bucket, String name) =>
    _api.getBytes('${objUrl(bucket, name)}?alt=media', project: p);

Future<void> deleteObject(String p, String bucket, String name) =>
    _api.delete(objUrl(bucket, name), project: p);

Future<void> uploadObject(String p, String bucket, String name, Uint8List bytes, String contentType) =>
    _api.postBytes('https://storage.googleapis.com/upload/storage/v1/b/$bucket/o', bytes,
        project: p, contentType: contentType, query: {'uploadType': 'media', 'name': name});

// ---------------------------------------------------------------- Hosting

const _fh = 'https://firebasehosting.googleapis.com/v1beta1';

Future<List<Map<String, dynamic>>> listSites(String p) async {
  final j = await _api.get('$_fh/projects/$p/sites', project: p, query: {'pageSize': '100'});
  return ((j?['sites'] as List?) ?? []).cast<Map<String, dynamic>>();
}

Future<List<Map<String, dynamic>>> listChannels(String p, String siteId) async {
  final j = await _api.get('$_fh/sites/$siteId/channels', project: p, query: {'pageSize': '100'});
  return ((j?['channels'] as List?) ?? []).cast<Map<String, dynamic>>();
}

Future<List<Map<String, dynamic>>> listReleases(String p, String siteId, {String channel = 'live'}) async {
  final j = await _api.get('$_fh/sites/$siteId/channels/$channel/releases',
      project: p, query: {'pageSize': '50'});
  return ((j?['releases'] as List?) ?? []).cast<Map<String, dynamic>>();
}

/// Vuelve a publicar una versión anterior en el canal live (rollback).
Future<void> rollbackTo(String p, String siteId, String versionName) =>
    _api.post('$_fh/sites/$siteId/channels/live/releases',
        project: p, query: {'versionName': versionName}, body: {'message': 'Restaurado desde Hoguera'});

// ---------------------------------------------------------------- Realtime Database

Future<List<Map<String, dynamic>>> listRtdbInstances(String p) async {
  final j = await _api.get('https://firebasedatabase.googleapis.com/v1beta/projects/$p/locations/-/instances',
      project: p, query: {'pageSize': '100'});
  return ((j?['instances'] as List?) ?? [])
      .cast<Map<String, dynamic>>()
      .where((i) => i['state'] != 'DELETED')
      .toList();
}

String _rtdbUrl(String base, String path) {
  final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final segs = path.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');
  return '$b/$segs.json';
}

/// Lectura superficial: los hijos que son objetos vienen como `true`.
Future<dynamic> rtdbShallow(String base, String path) =>
    _api.get(_rtdbUrl(base, path), query: {'shallow': 'true'});

Future<dynamic> rtdbGet(String base, String path) => _api.get(_rtdbUrl(base, path));

Future<void> rtdbSet(String base, String path, Object? value) => _api.put(_rtdbUrl(base, path), body: value);

Future<void> rtdbDelete(String base, String path) => _api.delete(_rtdbUrl(base, path));

// ---------------------------------------------------------------- Remote Config

const _rc = 'https://firebaseremoteconfig.googleapis.com/v1';

class RcTemplate {
  RcTemplate(this.json, this.etag);
  Map<String, dynamic> json;
  final String etag;
}

Future<RcTemplate> getRemoteConfig(String p) async {
  final r = await _api.send('GET', '$_rc/projects/$p/remoteConfig', project: p);
  return RcTemplate((r.json as Map?)?.cast<String, dynamic>() ?? {}, r.headers['etag'] ?? '*');
}

Future<void> publishRemoteConfig(String p, RcTemplate t) async {
  final body = Map<String, dynamic>.from(t.json)..remove('version');
  await _api.send('PUT', '$_rc/projects/$p/remoteConfig',
      project: p, body: body, extra: {'If-Match': t.etag, 'Content-Type': 'application/json; UTF-8'});
}

Future<List<Map<String, dynamic>>> listRcVersions(String p) async {
  final j = await _api.get('$_rc/projects/$p/remoteConfig:listVersions', project: p, query: {'pageSize': '30'});
  return ((j?['versions'] as List?) ?? []).cast<Map<String, dynamic>>();
}

Future<void> rollbackRc(String p, String version) =>
    _api.post('$_rc/projects/$p/remoteConfig:rollback', project: p, body: {'versionNumber': version});

// ---------------------------------------------------------------- App Check

const _ac = 'https://firebaseappcheck.googleapis.com/v1';

Future<List<Map<String, dynamic>>> listAppCheckServices(String p) async {
  final j = await _api.get('$_ac/projects/$p/services', project: p, query: {'pageSize': '50'});
  return ((j?['services'] as List?) ?? []).cast<Map<String, dynamic>>();
}

Future<void> setEnforcement(String p, String serviceName, String mode) => _api.patch('$_ac/$serviceName',
    project: p, query: {'updateMask': 'enforcementMode'}, body: {'enforcementMode': mode});

Future<List<Map<String, dynamic>>> listApps(String p) async {
  final j = await _api.get('https://firebase.googleapis.com/v1beta1/projects/$p:searchApps',
      project: p, query: {'pageSize': '100'});
  return ((j?['apps'] as List?) ?? []).cast<Map<String, dynamic>>();
}

/// Proveedores de atestación configurados para una app.
Future<List<String>> appAttestation(String p, Map<String, dynamic> app) async {
  final id = app['appId'];
  final kinds = switch (app['platform']) {
    'ANDROID' => {'playIntegrityConfig': 'Play Integrity', 'safetyNetConfig': 'SafetyNet'},
    'IOS' => {'deviceCheckConfig': 'DeviceCheck', 'appAttestConfig': 'App Attest'},
    _ => {'recaptchaEnterpriseConfig': 'reCAPTCHA Enterprise', 'recaptchaV3Config': 'reCAPTCHA v3'},
  };
  final out = <String>[];
  await Future.wait(kinds.entries.map((e) async {
    try {
      final j = await _api.get('$_ac/projects/$p/apps/$id/${e.key}', project: p);
      final configured = j is Map &&
          (j['tokenTtl'] != null || j['siteKey'] != null || j['siteSecretSet'] == true || j['keyId'] != null);
      if (configured) out.add(e.value);
    } catch (_) {}
  }));
  return out;
}

// ---------------------------------------------------------------- Extensions

Future<List<Map<String, dynamic>>> listExtensions(String p) async {
  final j = await _api.get('https://firebaseextensions.googleapis.com/v1beta/projects/$p/instances',
      project: p, query: {'pageSize': '100'});
  return ((j?['instances'] as List?) ?? []).cast<Map<String, dynamic>>();
}
