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

/// Römische Zahl für Runden-Abzeichen (1 → I, 4 → IV, 2024 → MMXXIV).
String romanNumeral(int n) {
  if (n <= 0) return '$n';
  const values = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
  const symbols = ['M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I'];
  final sb = StringBuffer();
  for (var i = 0; i < values.length; i++) {
    while (n >= values[i]) {
      sb.write(symbols[i]);
      n -= values[i];
    }
  }
  return sb.toString();
}

/// Bringt einen eingegebenen Nutzernamen in die Form, die an den Server geht. Dart entfernt mit
/// trim() jeden Whitespace (Tab, Zeilenumbruch, geschütztes Leerzeichen), Postgres nur normale
/// Leerzeichen. Deshalb schickt der Client immer den schon normalisierten Namen.
String normalizeUsername(String raw) => raw.trim().toLowerCase();

/// Prüft einen Nutzernamen wie der Server (3–20 Zeichen: a–z, 0–9, _). Gibt eine
/// Fehlermeldung zurück oder null, wenn der Name gültig ist.
String? validateUsername(String raw) {
  final u = normalizeUsername(raw);
  if (u.length < 3) return 'At least 3 characters';
  if (u.length > 20) return 'At most 20 characters';
  if (!RegExp(r'^[a-z0-9_]+$').hasMatch(u)) return 'Only letters, numbers and _';
  return null;
}
