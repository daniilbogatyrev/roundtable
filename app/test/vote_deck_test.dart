import 'package:flutter_test/flutter_test.dart';
import 'package:roundtable/screens/phases/vote_deck.dart';

// Abgeleitete Anforderungen aus „Abstimmen soll einladend wirken, nicht wie ein Feed“:
//   F2  Reihenfolge pro Spieler gemischt, „None of these“ zuletzt
//   F3  Abstimmen erst, wenn jede Karte einmal zu sehen war
List<Map<String, dynamic>> deck(int n, {bool withNone = true}) => [
      for (var i = 0; i < n; i++) {'id': 'b$i', 'is_none': false, 'body': 'Proposal $i'},
      if (withNone) {'id': 'none', 'is_none': true, 'body': 'None of these'},
    ];

List<String> ids(List<Map<String, dynamic>> cards) => [for (final c in cards) c['id'] as String];

void main() {
  group('F2 orderDeck', () {
    test('same player, same round: same order, whatever order the server returns', () {
      final cards = deck(5);
      final a = orderDeck(cards, 'player-1-branch-1');
      final b = orderDeck(cards.reversed.toList(), 'player-1-branch-1');
      expect(ids(a), ids(b));
    });

    test('different players see different orders', () {
      final cards = deck(5);
      final orders = {for (var p = 0; p < 20; p++) ids(orderDeck(cards, 'player-$p-branch-1-1')).join(',')};
      expect(orders.length, greaterThan(10), reason: '20 players, 120 possible orders');
    });

    test('every proposal comes first for someone (no position bias)', () {
      final cards = deck(4);
      final firsts = {for (var p = 0; p < 60; p++) orderDeck(cards, 'p$p-b-1').first['id']};
      expect(firsts, {'b0', 'b1', 'b2', 'b3'});
    });

    test('"None of these" is always the last card', () {
      for (var p = 0; p < 30; p++) {
        expect(orderDeck(deck(5), 'p$p').last['is_none'], isTrue);
      }
    });

    test('every card appears exactly once', () {
      final out = ids(orderDeck(deck(6), 'seed'));
      expect(out.length, 7);
      expect(out.toSet(), ids(deck(6)).toSet());
    });

    test('works without a none card and with a single proposal', () {
      expect(ids(orderDeck(deck(1, withNone: false), 's')), ['b0']);
      expect(orderDeck([], 's'), isEmpty);
    });
  });

  group('F3 SeenTracker', () {
    test('locked at the start, still locked one card short, unlocked after all', () {
      final cards = orderDeck(deck(3), 'p');
      final seen = SeenTracker();
      expect(seen.unlocked(cards, alreadyVoted: false), isFalse);
      expect(seen.remaining(cards), 4);
      for (final c in cards.take(3)) {
        seen.markSeen(c['id'] as String);
      }
      expect(seen.remaining(cards), 1);
      expect(seen.unlocked(cards, alreadyVoted: false), isFalse, reason: 'None card not seen yet');
      seen.markSeen(cards.last['id'] as String);
      expect(seen.unlocked(cards, alreadyVoted: false), isTrue);
    });

    test('markSeen reports only the first view', () {
      final seen = SeenTracker();
      expect(seen.markSeen('b0'), isTrue);
      expect(seen.markSeen('b0'), isFalse);
    });

    test('an existing vote unlocks immediately (app reopened)', () {
      expect(SeenTracker().unlocked(deck(3), alreadyVoted: true), isTrue);
    });

    test('a card removed by blocking its author no longer counts', () {
      final cards = deck(3);
      final seen = SeenTracker()
        ..markSeen('b0')
        ..markSeen('b1')
        ..markSeen('none');
      expect(seen.unlocked(cards, alreadyVoted: false), isFalse);
      final afterBlock = cards.where((c) => c['id'] != 'b2').toList();
      expect(seen.unlocked(afterBlock, alreadyVoted: false), isTrue);
    });
  });
}
