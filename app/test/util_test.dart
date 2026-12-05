import 'package:flutter_test/flutter_test.dart';
import 'package:roundtable/util.dart';

// Black-Box-Testentwurf für den Nutzernamen (Klausur Aufgabe 2).
// Regel: nach Trimmen und Kleinschreibung 3–20 Zeichen aus a–z, 0–9, _.
// Die Gegenstücke auf dem Server stehen in supabase/tests/boundary_test.sql.
void main() {
  group('validateUsername: Länge (Grenzwerte)', () {
    test('ÄK ungültig: zu kurz', () {
      expect(validateUsername(''), isNotNull, reason: 'leer');
      expect(validateUsername('ab'), isNotNull, reason: '2 = untere Grenze - 1');
      expect(validateUsername('   ab   '), isNotNull, reason: 'Leerzeichen zählen nicht');
    });
    test('ÄK gültig: 3 bis 20 Zeichen', () {
      expect(validateUsername('abc'), isNull, reason: '3 = untere Grenze');
      expect(validateUsername('socrates'), isNull, reason: 'Repräsentant');
      expect(validateUsername('a' * 20), isNull, reason: '20 = obere Grenze');
    });
    test('ÄK ungültig: zu lang', () {
      expect(validateUsername('a' * 21), isNotNull, reason: '21 = obere Grenze + 1');
    });
  });

  group('validateUsername: Zeichen', () {
    test('ÄK gültig: Kleinbuchstaben, Ziffern, Unterstrich', () {
      expect(validateUsername('kant_1724'), isNull);
      expect(validateUsername('___'), isNull);
      expect(validateUsername('123'), isNull);
    });
    test('ÄK gültig nach Normalisierung: Großbuchstaben, Rand-Whitespace', () {
      expect(validateUsername('Plato_42'), isNull);
      expect(validateUsername('  hume  '), isNull);
      expect(validateUsername('hume\t'), isNull, reason: 'Tab am Ende (Einfügen aus Zwischenablage)');
      expect(validateUsername(' hume\n'), isNull, reason: 'geschütztes Leerzeichen, Zeilenumbruch');
    });
    test('ÄK ungültig: andere Zeichen', () {
      expect(validateUsername('de beauvoir'), isNotNull, reason: 'Leerzeichen in der Mitte');
      expect(validateUsername('kant!'), isNotNull, reason: 'Sonderzeichen');
      expect(validateUsername('a-b'), isNotNull, reason: 'Bindestrich');
      expect(validateUsername('müller'), isNotNull, reason: 'Umlaut');
      expect(validateUsername('😀😀😀'), isNotNull, reason: 'Emoji');
    });
  });

  group('normalizeUsername', () {
    // Fehler, den die Grenzwertanalyse gefunden hat: Der Client hielt "hume\t" für gültig, schickte
    // aber den rohen Text an username_available(). Postgres entfernt keinen Tab, also meldete die
    // App fälschlich "That name is taken".
    test('entfernt jeden Rand-Whitespace, bevor der Name zum Server geht', () {
      expect(normalizeUsername('  Hume\t'), 'hume');
      expect(normalizeUsername(' hume\n'), 'hume');
    });
    test('was validateUsername akzeptiert, entspricht nach Normalisierung der Server-Regel', () {
      final server = RegExp(r'^[a-z0-9_]{3,20}$');
      for (final raw in ['abc', 'a' * 20, 'Plato_42', '  hume  ', 'hume\t', ' hume\n']) {
        expect(validateUsername(raw), isNull);
        expect(server.hasMatch(normalizeUsername(raw)), isTrue, reason: raw);
      }
    });
  });

  group('seededShuffle', () {
    // Feste Erwartungswerte: Hash und Zufallsgenerator sind selbst implementiert, also liefern
    // Dart-VM (Android) und JavaScript (Web) dieselbe Reihenfolge. Mit String.hashCode und
    // dart:math Random wäre das nicht garantiert.
    test('FNV-1a reference values', () {
      expect(fnv1a32(''), 0x811C9DC5);
      expect(fnv1a32('a'), 0xE40C292C);
      expect(fnv1a32('foobar'), 0xBF9CF968);
    });
    test('is a deterministic permutation', () {
      final a = seededShuffle(List.generate(10, (i) => i), 'player-branch-1');
      expect(a, seededShuffle(List.generate(10, (i) => i), 'player-branch-1'));
      expect(a.toSet(), Set.of(List.generate(10, (i) => i)));
      expect(a, isNot(List.generate(10, (i) => i)));
      // Auf Dart-VM und mit --platform chrome (JavaScript) geprüft: dieselbe Reihenfolge.
      expect(a, [2, 4, 3, 9, 7, 6, 0, 5, 8, 1]);
    });
  });
}
