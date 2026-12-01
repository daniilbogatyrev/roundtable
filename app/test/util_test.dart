import 'package:flutter_test/flutter_test.dart';
import 'package:roundtable/util.dart';

void main() {
  test('validateUsername mirrors the server rule', () {
    expect(validateUsername('socrates'), isNull);
    expect(validateUsername('Plato_42'), isNull, reason: 'case is folded like on the server');
    expect(validateUsername('  hume  '), isNull, reason: 'trimmed');
    expect(validateUsername('ab'), isNotNull);
    expect(validateUsername('a' * 21), isNotNull);
    expect(validateUsername('de beauvoir'), isNotNull);
    expect(validateUsername('kant!'), isNotNull);
  });
}
