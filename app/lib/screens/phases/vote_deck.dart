import '../../util.dart';

/// Reine Logik des Abstimmungs-Decks, ohne Flutter und ohne Supabase, damit sie sich direkt
/// testen lässt (test/vote_deck_test.dart).
///
/// Abgeleitet aus der Qualitätsanforderung „Abstimmen soll einladend und natürlich wirken,
/// nicht wie ein Feed“:
///   F1  Vorschläge einzeln als Karten, seitlich zu wischen (vote_view.dart)
///   F2  Reihenfolge pro Spieler gemischt                       (orderDeck)
///   F3  Abstimmen erst, wenn jede Karte einmal zu sehen war     (SeenTracker)

/// Ordnet die Karten für einen Spieler: Vorschläge stabil gemischt, „None of these“ immer
/// zuletzt. Die Eingabe wird vorher nach ID sortiert, damit ein erneutes Laden in anderer
/// Reihenfolge die Karten nicht durcheinanderwirft.
List<Map<String, dynamic>> orderDeck(List<Map<String, dynamic>> blocks, String seed) {
  final sorted = [...blocks]..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
  final proposals = sorted.where((b) => b['is_none'] != true).toList();
  final none = sorted.where((b) => b['is_none'] == true);
  return [...seededShuffle(proposals, seed), ...none];
}

/// Merkt sich, welche Karten der Spieler schon gesehen hat.
class SeenTracker {
  final Set<String> _seen = {};

  /// Liefert true, wenn die Karte neu gesehen wurde.
  bool markSeen(String id) => _seen.add(id);

  bool isSeen(String id) => _seen.contains(id);

  /// Zahl der noch nicht gesehenen Karten. Karten, die nicht mehr im Deck sind (z. B. weil der
  /// Autor blockiert wurde), zählen nicht mit.
  int remaining(List<Map<String, dynamic>> cards) => cards.where((c) => !_seen.contains(c['id'])).length;

  /// Abstimmen ist frei, wenn alle Karten gesehen wurden oder schon eine Stimme existiert
  /// (z. B. nach erneutem Öffnen der App).
  bool unlocked(List<Map<String, dynamic>> cards, {required bool alreadyVoted}) =>
      alreadyVoted || remaining(cards) == 0;
}
