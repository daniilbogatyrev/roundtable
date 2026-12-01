import 'package:flutter_test/flutter_test.dart';
import 'package:roundtable/tree/tree_layout.dart';
import 'package:roundtable/tree/tree_model.dart';
import 'package:roundtable/util.dart';

var _t = 0;
TreeBlock blk(String id, String branch, String? parent, int round, String status, {int votes = 0}) => TreeBlock(
      id: id,
      branchId: branch,
      parentId: parent,
      authorId: 'u-$id',
      author: 'Author $id',
      body: 'Body of $id',
      round: round,
      status: status,
      votes: votes,
      createdAt: DateTime(2026, 1, 1).add(Duration(seconds: _t++)),
    );

TreeBranch br(String id, String? origin, String? head, String phase, int round, int order) => TreeBranch(
      id: id,
      originBlockId: origin,
      headBlockId: head,
      phase: phase,
      round: round,
      createdAt: DateTime(2026, 1, 1).add(Duration(minutes: order)),
    );

/// Hauptstrang M: a → c → (Runde 3 ohne Konsens) → g, läuft gerade in Runde 5 (Abstimmung).
/// Fork F1 aus f (Runde 1): f → f2 → f3, daraus verschachtelter Fork F2 aus h.
final blocks = [
  blk('a', 'M', null, 1, 'winner', votes: 2),
  blk('b', 'M', null, 1, 'dropped', votes: 1),
  blk('f', 'F1', null, 1, 'forked', votes: 2),
  blk('c', 'M', 'a', 2, 'winner', votes: 3),
  blk('d', 'M', 'a', 2, 'dropped'),
  blk('f2', 'F1', 'f', 2, 'winner', votes: 2),
  blk('x', 'F1', 'f', 2, 'dropped'),
  blk('e', 'M', 'c', 3, 'dropped'),
  blk('h', 'F2', 'f2', 3, 'forked', votes: 2),
  blk('f3', 'F1', 'f2', 3, 'winner', votes: 2),
  blk('g', 'M', 'c', 4, 'winner', votes: 2),
  blk('p1', 'M', 'g', 5, 'proposed'),
];
final branches = [
  br('M', null, 'g', 'voting', 5, 0),
  br('F1', 'f', 'f3', 'closed', 4, 1),
  br('F2', 'h', 'h', 'suggesting', 4, 2),
];

DiscussionTree build({String? mine = 'M', Set<String> expanded = const {}}) =>
    buildTree(title: 'Is the mind the brain?', blocks: blocks, branches: branches, myBranchId: mine, expandedDecks: expanded);

void main() {
  test('builds trunk, forks, decks, ground truth and live node', () {
    final t = build();
    final root = t.root;
    expect(root.kind, NodeKind.question);
    expect(root.main!.id, 'a');
    expect(root.others.map((n) => n.id), ['f', 'deck:root']);

    final trunkIds = <String>[];
    for (TreeNode? n = root.main; n != null; n = n.main) {
      trunkIds.add(n.id);
    }
    expect(trunkIds, ['a', 'c', 'g', 'truth', 'live:M']);
    expect(t.byId('truth')!.block!.id, 'g', reason: 'ground truth shows the trunk head');
    expect(t.byId('live:M')!.blocks.map((b) => b.id), ['p1']);
    expect(t.byId('deck:c')!.blocks.map((b) => b.id), ['e'], reason: 'round without consensus');

    final f = t.byId('f')!;
    expect(f.kind, NodeKind.forkRoot);
    expect(f.main!.id, 'f2');
    expect(f.main!.main!.id, 'f3');
    expect(t.byId('f3')!.main, isNull, reason: 'closed fork has no live node');
    expect(t.byId('h')!.kind, NodeKind.forkRoot);
    expect(t.byId('live:F2'), isNotNull);
    expect(t.byId('h')!.colorIndex, isNot(t.byId('f')!.colorIndex));

    expect(t.focus.id, 'live:M');
    expect(t.byId('c')!.mine, isTrue);
    expect(t.byId('f2')!.mine, isFalse);
    expect(build(mine: 'F2').focus.id, 'live:F2');
    expect(build(mine: 'F1').focus.id, 'f3');
  });

  test('decks expand into individual dropped nodes', () {
    final t = build(expanded: {'deck:a'});
    expect(t.byId('deck:a'), isNull);
    expect(t.byId('d')!.kind, NodeKind.dropped);
    expect(t.byId('deck:root'), isNotNull);
    final all = buildTree(title: 'q', blocks: blocks, branches: branches, expandAll: true);
    expect(all.nodes.where((n) => n.kind == NodeKind.deck), isEmpty);
    expect(all.nodes.where((n) => n.kind == NodeKind.dropped).length, 4);
  });

  for (final expanded in [false, true]) {
    test('layout has no overlaps and straight lanes (expanded: $expanded)', () {
      final t = buildTree(title: 'q', blocks: blocks, branches: branches, myBranchId: 'M', expandAll: expanded);
      final l = layoutTree(t);

      final rects = t.nodes.map(l.rectOf).toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), isFalse, reason: '${t.nodes[i].id} overlaps ${t.nodes[j].id}');
        }
      }
      for (final n in t.nodes.skip(1)) {
        expect(l.rectOf(n).left, greaterThan(l.rectOf(n.parent!).right), reason: '${n.id} right of parent');
      }
      for (final r in rects) {
        expect(r.top, greaterThanOrEqualTo(0));
        expect(r.bottom, lessThanOrEqualTo(l.size.height));
        expect(r.right, lessThanOrEqualTo(l.size.width));
      }

      double cy(String id) => l.rectOf(t.byId(id)!).center.dy;
      for (final id in ['a', 'c', 'g', 'truth', 'live:M']) {
        expect(cy(id), cy('question'), reason: 'trunk is straight at $id');
      }
      expect(cy('f2'), cy('f'));
      expect(cy('f3'), cy('f'));
      expect(cy('live:F2'), cy('h'));
      expect(l.rectOf(t.byId('truth')!).left, greaterThan(l.rectOf(t.byId('g')!).right));
      expect(l.edges.length, t.nodes.length - 1);
    });
  }

  test('empty table still has a question and a live node', () {
    final t = buildTree(title: 'q', blocks: const [], branches: [br('M', null, null, 'suggesting', 1, 0)], myBranchId: 'M');
    expect(t.root.main!.kind, NodeKind.live);
    expect(t.focus.kind, NodeKind.live);
    final l = layoutTree(t);
    expect(l.rects.length, 2);
  });

  test('roman numerals', () {
    expect([1, 4, 9, 14, 40, 2026].map(romanNumeral), ['I', 'IV', 'IX', 'XIV', 'XL', 'MMXXVI']);
  });
}
