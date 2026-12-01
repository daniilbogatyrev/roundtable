import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/arena.dart';
import 'tree_layout.dart';
import 'tree_model.dart';

/// Zeichnet die Verbindungen des Baums als Bézierkurven von links nach rechts.
///
/// Stamm: dickes, leuchtendes Gold. Forks: in ihrer Branch-Farbe. Nicht gewählte
/// Vorschläge: dünn gestrichelt. Laufende Runden: wandernde Striche.
class TreeEdgesPainter extends CustomPainter {
  TreeEdgesPainter({
    required this.edges,
    required this.rectOf,
    required this.revealOf,
    required this.flow,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final List<TreeEdge> edges;
  final Rect Function(TreeNode) rectOf;

  /// Anteil (0..1) einer Kante, der während des Intros schon gezeichnet ist, nach Zieltiefe.
  final double Function(int depth) revealOf;
  final Animation<double> flow;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in edges) {
      final fraction = revealOf(e.to.depth);
      if (fraction <= 0) continue;

      final a = rectOf(e.from).centerRight;
      final b = rectOf(e.to).centerLeft;
      final mx = (a.dx + b.dx) / 2;
      var path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
      if (fraction < 1) path = _partial(path, fraction);

      final color = ArenaColors.branch(e.colorIndex);
      switch (e.kind) {
        case EdgeKind.trunk:
          canvas.drawPath(path, _stroke(ArenaColors.goldGlow.withValues(alpha: 0.30), 12, blur: 8));
          canvas.drawPath(path, _stroke(ArenaColors.gold, 4));
        case EdgeKind.fork:
          canvas.drawPath(path, _stroke(color.withValues(alpha: 0.25), 9, blur: 6));
          canvas.drawPath(path, _stroke(color, 3));
        case EdgeKind.dropped:
          canvas.drawPath(_dashed(path, 5, 6, 0), _stroke(ArenaColors.marble.withValues(alpha: 0.28), 1.5));
        case EdgeKind.live:
          final phase = flow.value * 24;
          canvas.drawPath(path, _stroke(color.withValues(alpha: 0.15), 8, blur: 6));
          canvas.drawPath(_dashed(path, 10, 14, phase), _stroke(color.withValues(alpha: 0.9), 2.5));
      }
    }
  }

  static Paint _stroke(Color c, double width, {double? blur}) {
    final p = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    if (blur != null) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    return p;
  }

  static Path _partial(Path src, double fraction) {
    final out = Path();
    for (final m in src.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * fraction), Offset.zero);
    }
    return out;
  }

  /// Gestrichelte Variante eines Pfads; [phase] verschiebt die Striche entlang der Kurve.
  static Path _dashed(Path src, double dash, double gap, double phase) {
    final out = Path();
    final period = dash + gap;
    for (final ui.PathMetric m in src.computeMetrics()) {
      var start = (phase % period) - period;
      while (start < m.length) {
        final s = math.max(start, 0.0);
        final e = math.min(start + dash, m.length);
        if (e > s) out.addPath(m.extractPath(s, e), Offset.zero);
        start += period;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(TreeEdgesPainter old) => true;
}
