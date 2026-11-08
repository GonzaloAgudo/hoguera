import 'package:flutter_test/flutter_test.dart';
import 'package:hoguera/services/firestore_value.dart';

void main() {
  test('parse y edición de valores de Firestore', () {
    expect(parseField(FsType.integer, '42'), {'integerValue': '42'});
    expect(parseField(FsType.double, '3,5'), {'doubleValue': 3.5});
    final m = parseField(FsType.map, '{"a": 1, "b": [true, "x"]}');
    expect(toPlain(m), {'a': 1, 'b': [true, 'x']});
    expect(typeOf(m), FsType.map);
    expect(guessValue('"12"'), {'stringValue': '12'});
    expect(guessValue('12'), {'integerValue': '12'});
    expect(() => parseField(FsType.integer, 'x'), throwsFormatException);
    final g = parseField(FsType.geopoint, '40.4, -3.7');
    expect(editText(g), '40.4, -3.7');
  });
}

