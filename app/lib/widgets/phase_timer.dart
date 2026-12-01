import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/arena.dart';
import '../util.dart';

/// Countdown bis [endsAt] als leerlaufender Goldring. Läuft er ab, wird [onExpired] (alle paar
/// Sekunden) aufgerufen, damit der Server den Phasenwechsel ausführt, auch wenn gerade kein
/// Cron-Lauf stattfand.
class PhaseTimer extends StatefulWidget {
  const PhaseTimer({super.key, required this.endsAt, required this.onExpired, this.startedAt});

  final DateTime? endsAt;
  final DateTime? startedAt;
  final VoidCallback onExpired;

  @override
  State<PhaseTimer> createState() => _PhaseTimerState();
}

class _PhaseTimerState extends State<PhaseTimer> {
  Timer? _t;
  int _ticksSinceExpired = 0;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      final end = widget.endsAt;
      if (end != null && end.isBefore(DateTime.now())) {
        if (_ticksSinceExpired++ % 4 == 0) widget.onExpired();
      } else {
        _ticksSinceExpired = 0;
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = widget.endsAt;
    if (end == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final left = end.difference(now);
    final start = widget.startedAt;
    final total = start == null ? null : end.difference(start).inMilliseconds;
    final fraction = (total == null || total <= 0) ? 1.0 : (left.inMilliseconds / total).clamp(0.0, 1.0);
    final urgent = left.inSeconds <= 30;
    final color = urgent ? ArenaColors.terracotta : ArenaColors.gold;
    return SizedBox(
      width: 64,
      height: 64,
      child: CustomPaint(
        painter: _RingPainter(fraction: fraction, color: color),
        child: Center(
          child: Text(
            formatCountdown(left),
            style: ArenaText.heading(size: 13, color: color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.fraction, required this.color});
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(4);
    canvas.drawArc(r, 0, math.pi * 2, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = ArenaColors.marble.withValues(alpha: 0.12));
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * fraction, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = color
          ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 2));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.fraction != fraction || old.color != color;
}
