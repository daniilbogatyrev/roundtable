import 'package:flutter_test/flutter_test.dart';
import 'package:roundtable/util.dart';

void main() {
  test('formatCountdown', () {
    expect(formatCountdown(const Duration(seconds: 65)), '1:05');
    expect(formatCountdown(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(formatCountdown(const Duration(seconds: -4)), '0:00');
  });

  test('seededShuffle is stable per seed and keeps all items', () {
    final items = List.generate(20, (i) => i);
    final a = seededShuffle(items, 'user-1-round-1');
    expect(seededShuffle(items, 'user-1-round-1'), a);
    expect(a.toSet(), items.toSet());
    expect(seededShuffle(items, 'user-2-round-1'), isNot(a));
  });
}
