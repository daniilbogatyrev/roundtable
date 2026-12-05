/// "m:ss" bzw. "h:mm:ss" für Countdown-Anzeigen.
String formatCountdown(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

/// Stabile, pro Nutzer und Runde unterschiedliche Reihenfolge der Vorschläge,
/// damit niemand durch die Position bevorzugt wird. Hash und Zufallsgenerator sind selbst
/// implementiert (32 Bit), damit Web und Android für denselben Seed dieselbe Reihenfolge liefern;
/// String.hashCode und dart:math Random sind dafür nicht garantiert.
List<T> seededShuffle<T>(List<T> items, String seed) {
  var x = fnv1a32(seed);
  if (x == 0) x = 0x9E3779B9;
  int next() {
    // xorshift32, nach jedem Schritt auf 32 Bit begrenzt.
    x = (x ^ (x << 13)) & 0xFFFFFFFF;
    x = (x ^ (x >> 17)) & 0xFFFFFFFF;
    x = (x ^ (x << 5)) & 0xFFFFFFFF;
    return x;
  }

  final out = [...items];
  for (var i = out.length - 1; i > 0; i--) {
    final j = next() % (i + 1);
    final t = out[i];
    out[i] = out[j];
    out[j] = t;
  }
  return out;
}

/// FNV-1a (32 Bit) über die UTF-16-Codeeinheiten. Die Multiplikation ist zerlegt, damit sie
/// auch im Web (JavaScript-Zahlen mit 53 Bit) exakt bleibt.
int fnv1a32(String s) {
  var h = 0x811C9DC5;
  for (final c in s.codeUnits) {
    h = (h ^ c) & 0xFFFFFFFF;
    h = (((h << 24) & 0xFFFFFFFF) + h * 403) & 0xFFFFFFFF; // h * 16777619
  }
  return h;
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
