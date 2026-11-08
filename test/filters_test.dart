import 'package:flutter_test/flutter_test.dart';
import 'package:hoguera/screens/collection_screen.dart';
import 'package:hoguera/services/firebase.dart';
import 'package:hoguera/services/firestore_value.dart';

void main() {
  test('detecta campos, tipos y valores frecuentes', () {
    final docs = [
      {
        'name': 'a',
        'fields': {
          'userId': {'stringValue': 'u1'},
          'nota': {'integerValue': '7'},
          'perfil': {
            'mapValue': {
              'fields': {'ciudad': {'stringValue': 'Madrid'}}
            }
          },
          'tags': {
            'arrayValue': {'values': [{'stringValue': 'x'}]}
          },
        }
      },
      {
        'name': 'b',
        'fields': {
          'userId': {'stringValue': 'u1'},
          'nota': {'integerValue': '9'},
        }
      },
    ];
    final f = inferFields(docs);
    expect(f['userId']!.type, FsType.string);
    expect(f['userId']!.counts['u1'], 2);
    expect(f['nota']!.type, FsType.integer);
    expect(f['perfil.ciudad']!.values.keys, contains('Madrid'));
    expect(f['tags']!.type, FsType.array);
    expect(opsFor(FsType.array), ['ARRAY_CONTAINS']);
  });

  test('etiquetas y rutas de campo', () {
    expect(Cond('nota', 'GREATER_THAN', {'integerValue': '5'}, type: FsType.integer).label, 'nota mayor que 5');
    expect(quoteFieldPath('perfil.ciudad'), 'perfil.ciudad');
    expect(quoteFieldPath('mi campo.x'), '`mi campo`.x');
  });
}
