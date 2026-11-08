import 'dart:convert';

/// Tipos de valor de Firestore que el editor sabe manejar.
enum FsType { string, integer, double, boolean, nulo, timestamp, map, array, geopoint, reference, bytes }

extension FsTypeName on FsType {
  String get label => switch (this) {
        FsType.string => 'texto',
        FsType.integer => 'entero',
        FsType.double => 'decimal',
        FsType.boolean => 'booleano',
        FsType.nulo => 'null',
        FsType.timestamp => 'fecha',
        FsType.map => 'mapa',
        FsType.array => 'lista',
        FsType.geopoint => 'geopunto',
        FsType.reference => 'referencia',
        FsType.bytes => 'bytes',
      };
}

/// Un campo editable: tipo + representación en texto.
class FsField {
  FsField(this.name, this.type, this.text);
  String name;
  FsType type;
  String text;
}

FsType typeOf(Map<String, dynamic> v) {
  if (v.containsKey('stringValue')) return FsType.string;
  if (v.containsKey('integerValue')) return FsType.integer;
  if (v.containsKey('doubleValue')) return FsType.double;
  if (v.containsKey('booleanValue')) return FsType.boolean;
  if (v.containsKey('timestampValue')) return FsType.timestamp;
  if (v.containsKey('mapValue')) return FsType.map;
  if (v.containsKey('arrayValue')) return FsType.array;
  if (v.containsKey('geoPointValue')) return FsType.geopoint;
  if (v.containsKey('referenceValue')) return FsType.reference;
  if (v.containsKey('bytesValue')) return FsType.bytes;
  return FsType.nulo;
}

/// Convierte un valor tipado de Firestore a JSON "normal" (para mapas/listas).
dynamic toPlain(Map<String, dynamic> v) {
  switch (typeOf(v)) {
    case FsType.string:
      return v['stringValue'];
    case FsType.integer:
      return int.tryParse('${v['integerValue']}') ?? v['integerValue'];
    case FsType.double:
      return (v['doubleValue'] as num).toDouble();
    case FsType.boolean:
      return v['booleanValue'];
    case FsType.nulo:
      return null;
    case FsType.timestamp:
      return v['timestampValue'];
    case FsType.map:
      final f = (v['mapValue']?['fields'] as Map<String, dynamic>?) ?? {};
      return f.map((k, e) => MapEntry(k, toPlain(e as Map<String, dynamic>)));
    case FsType.array:
      final a = (v['arrayValue']?['values'] as List?) ?? [];
      return a.map((e) => toPlain(e as Map<String, dynamic>)).toList();
    case FsType.geopoint:
      return {'lat': v['geoPointValue']['latitude'], 'lng': v['geoPointValue']['longitude']};
    case FsType.reference:
      return v['referenceValue'];
    case FsType.bytes:
      return v['bytesValue'];
  }
}

/// Convierte JSON normal a valor tipado (inferencia para mapas/listas).
Map<String, dynamic> fromPlain(dynamic p) {
  if (p == null) return {'nullValue': null};
  if (p is bool) return {'booleanValue': p};
  if (p is int) return {'integerValue': '$p'};
  if (p is double) return {'doubleValue': p};
  if (p is String) return {'stringValue': p};
  if (p is List) return {'arrayValue': {'values': p.map(fromPlain).toList()}};
  if (p is Map) {
    return {
      'mapValue': {'fields': p.map((k, e) => MapEntry('$k', fromPlain(e)))}
    };
  }
  return {'stringValue': '$p'};
}

/// Texto para mostrar en listas (resumido).
String preview(Map<String, dynamic> v, {int max = 80}) {
  final t = typeOf(v);
  String s;
  switch (t) {
    case FsType.string:
      s = '"${v['stringValue']}"';
    case FsType.map:
    case FsType.array:
      s = jsonEncode(toPlain(v));
    default:
      s = '${toPlain(v)}';
  }
  return s.length > max ? '${s.substring(0, max)}…' : s;
}

/// Texto editable de un valor.
String editText(Map<String, dynamic> v) {
  switch (typeOf(v)) {
    case FsType.map:
    case FsType.array:
      return const JsonEncoder.withIndent('  ').convert(toPlain(v));
    case FsType.geopoint:
      return '${v['geoPointValue']['latitude'] ?? 0}, ${v['geoPointValue']['longitude'] ?? 0}';
    case FsType.nulo:
      return '';
    default:
      return '${toPlain(v)}';
  }
}

/// Convierte el texto del editor al valor tipado. Lanza FormatException si no vale.
Map<String, dynamic> parseField(FsType type, String text) {
  final t = text.trim();
  switch (type) {
    case FsType.string:
      return {'stringValue': text};
    case FsType.integer:
      final n = int.tryParse(t);
      if (n == null) throw FormatException('"$t" no es un entero');
      return {'integerValue': '$n'};
    case FsType.double:
      final d = double.tryParse(t.replaceAll(',', '.'));
      if (d == null) throw FormatException('"$t" no es un número decimal');
      return {'doubleValue': d};
    case FsType.boolean:
      if (t != 'true' && t != 'false') throw const FormatException('Usa true o false');
      return {'booleanValue': t == 'true'};
    case FsType.nulo:
      return {'nullValue': null};
    case FsType.timestamp:
      final d = DateTime.tryParse(t);
      if (d == null) throw FormatException('Fecha no válida: "$t" (usa 2026-01-31T10:00:00Z)');
      return {'timestampValue': d.toUtc().toIso8601String()};
    case FsType.map:
      final j = jsonDecode(t.isEmpty ? '{}' : t);
      if (j is! Map) throw const FormatException('Un mapa debe ser un objeto JSON {...}');
      return fromPlain(j);
    case FsType.array:
      final j = jsonDecode(t.isEmpty ? '[]' : t);
      if (j is! List) throw const FormatException('Una lista debe ser un array JSON [...]');
      return fromPlain(j);
    case FsType.geopoint:
      final parts = t.split(RegExp(r'[,\s]+')).where((e) => e.isNotEmpty).toList();
      if (parts.length != 2) throw const FormatException('Usa "latitud, longitud"');
      final lat = double.tryParse(parts[0]);
      final lng = double.tryParse(parts[1]);
      if (lat == null || lng == null) throw const FormatException('Coordenadas no válidas');
      return {
        'geoPointValue': {'latitude': lat, 'longitude': lng}
      };
    case FsType.reference:
      return {'referenceValue': t};
    case FsType.bytes:
      return {'bytesValue': t};
  }
}

/// Valor para filtros: intenta número/bool, si no texto.
Map<String, dynamic> guessValue(String text) {
  final t = text.trim();
  if (t == 'true' || t == 'false') return {'booleanValue': t == 'true'};
  if (t == 'null') return {'nullValue': null};
  final i = int.tryParse(t);
  if (i != null) return {'integerValue': '$i'};
  final d = double.tryParse(t);
  if (d != null) return {'doubleValue': d};
  if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) {
    return {'stringValue': t.substring(1, t.length - 1)};
  }
  return {'stringValue': t};
}
