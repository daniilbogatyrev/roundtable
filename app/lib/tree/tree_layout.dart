import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'tree_model.dart';

enum EdgeKind { trunk, fork, dropped, live }

class TreeEdge {
  const TreeEdge(this.from, this.to, this.kind, this.colorIndex);
  final TreeNode from;
  final TreeNode to;
  final EdgeKind kind;
  final int colorIndex;
}

class TreeLayout {
  const TreeLayout({required this.rects, required this.edges, required this.size});

  final Map<String, Rect> rects;
  final List<TreeEdge> edges;
  final Size size;

  Rect rectOf(TreeNode n) => rects[n.id]!;
}

/// Feste Kartengrößen je Knotenart.
Size nodeSize(NodeKind kind) => switch (kind) {
      NodeKind.question => const Size(260, 190),
      NodeKind.groundTruth => const Size(260, 176),
      NodeKind.trunk || NodeKind.forkRoot || NodeKind.forkWinner => const Size(240, 148),
      NodeKind.deck => const Size(200, 92),
      NodeKind.dropped => const Size(220, 112),
      NodeKind.live => const Size(220, 120),
    };

const double columnWidth = 330;
const double maxNodeWidth = 260;
const double verticalGap = 32;
const double canvasPadding = 120;

EdgeKind edgeKindFor(TreeNode child) => switch (child.kind) {
      NodeKind.trunk || NodeKind.groundTruth || NodeKind.question => EdgeKind.trunk,
      NodeKind.forkRoot || NodeKind.forkWinner => EdgeKind.fork,
      NodeKind.deck || NodeKind.dropped => EdgeKind.dropped,
      NodeKind.live => EdgeKind.live,
    };

/// Horizontales Baumlayout von links nach rechts.
///
/// x ergibt sich aus der Tiefe (eine Spalte je Runde). Der geradeaus laufende Nachfolger
/// bleibt auf der Höhe seines Elternknotens, so dass Stamm und Fork-Stränge gerade Linien
/// bilden. Abzweigungen werden spaltenweise über Konturen ober- bzw. unterhalb gestapelt:
/// nicht gewählte Vorschläge oben, Forks abwechselnd unten und oben.
TreeLayout layoutTree(DiscussionTree tree) {
  final offsets = <TreeNode, double>{};

  _Contour lay(TreeNode n) {
    final h = nodeSize(n.kind).height;
    final c = _Contour()
      ..top.add(-h / 2)
      ..bottom.add(h / 2);

    if (n.main != null) {
      offsets[n.main!] = 0;
      c.merge(lay(n.main!), 0);
    }

    var forkCount = 0;
    for (final child in n.others) {
      final cc = lay(child);
      final above = child.isDropLike || (forkCount++).isOdd;
      double? o;
      for (var d = 0; d < cc.length; d++) {
        final idx = d + 1;
        if (idx >= c.length) break;
        final candidate = above ? c.top[idx] - verticalGap - cc.bottom[d] : c.bottom[idx] + verticalGap - cc.top[d];
        o = o == null ? candidate : (above ? math.min(o, candidate) : math.max(o, candidate));
      }
      o ??= 0;
      offsets[child] = o;
      c.merge(cc, o);
    }
    return c;
  }

  lay(tree.root);

  // Absolute Positionen.
  final centerY = <TreeNode, double>{};
  for (final n in tree.nodes) {
    centerY[n] = n.parent == null ? 0 : centerY[n.parent!]! + offsets[n]!;
  }
  var minTop = double.infinity;
  var maxBottom = double.negativeInfinity;
  for (final n in tree.nodes) {
    final h = nodeSize(n.kind).height;
    minTop = math.min(minTop, centerY[n]! - h / 2);
    maxBottom = math.max(maxBottom, centerY[n]! + h / 2);
  }
  final shift = canvasPadding - minTop;

  final rects = <String, Rect>{};
  for (final n in tree.nodes) {
    final s = nodeSize(n.kind);
    final x = canvasPadding + n.depth * columnWidth + (maxNodeWidth - s.width) / 2;
    rects[n.id] = Rect.fromCenter(
      center: Offset(x + s.width / 2, centerY[n]! + shift),
      width: s.width,
      height: s.height,
    );
  }

  final edges = <TreeEdge>[
    for (final n in tree.nodes)
      for (final c in n.children)
        TreeEdge(n, c, edgeKindFor(c), c.isDropLike ? n.colorIndex : c.colorIndex),
  ];

  final size = Size(
    canvasPadding * 2 + tree.maxDepth * columnWidth + maxNodeWidth,
    maxBottom - minTop + canvasPadding * 2,
  );
  return TreeLayout(rects: rects, edges: edges, size: size);
}

/// Obere und untere Ausdehnung eines Teilbaums je Spalte, relativ zu seiner Wurzel.
class _Contour {
  final top = <double>[];
  final bottom = <double>[];

  int get length => top.length;

  /// Fügt die Kontur eines Kindes (eine Spalte weiter rechts) mit Versatz [o] hinzu.
  void merge(_Contour child, double o) {
    for (var d = 0; d < child.length; d++) {
      final idx = d + 1;
      if (idx < length) {
        top[idx] = math.min(top[idx], child.top[d] + o);
        bottom[idx] = math.max(bottom[idx], child.bottom[d] + o);
      } else {
        top.add(child.top[d] + o);
        bottom.add(child.bottom[d] + o);
      }
    }
  }
}
