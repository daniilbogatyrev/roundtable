import 'dart:math';

/// "m:ss" bzw. "h:mm:ss" für Countdown-Anzeigen.
String formatCountdown(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

/// Stabile, pro Nutzer und Runde unterschiedliche Reihenfolge der Vorschläge,
/// damit niemand durch die Position bevorzugt wird.
List<T> seededShuffle<T>(List<T> items, String seed) {
  final rng = Random(seed.hashCode);
  return [...items]..shuffle(rng);
}
