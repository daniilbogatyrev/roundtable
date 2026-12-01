import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/arena.dart';

const philosopherQuotes = [
  ('The unexamined life is not worth living.', 'Socrates'),
  ('I know that I know nothing.', 'Socrates'),
  ('Wonder is the feeling of a philosopher, and philosophy begins in wonder.', 'Plato'),
  ('It is the mark of an educated mind to entertain a thought without accepting it.', 'Aristotle'),
  ('No man ever steps in the same river twice.', 'Heraclitus'),
  ('Dare to know!', 'Kant'),
  ('The owl of Minerva spreads its wings only with the falling of the dusk.', 'Hegel'),
  ('Whereof one cannot speak, thereof one must be silent.', 'Wittgenstein'),
];

/// Wechselnde Zitate als "Ladetipps" während des Wartens.
class QuoteCarousel extends StatefulWidget {
  const QuoteCarousel({super.key});

  @override
  State<QuoteCarousel> createState() => _QuoteCarouselState();
}

class _QuoteCarouselState extends State<QuoteCarousel> {
  int _i = math.Random().nextInt(philosopherQuotes.length);
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 7), (_) {
      if (mounted) setState(() => _i = (_i + 1) % philosopherQuotes.length);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (quote, author) = philosopherQuotes[_i];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      child: Column(key: ValueKey(_i), children: [
        Text('“$quote”',
            textAlign: TextAlign.center,
            style: ArenaText.body(size: 15, color: ArenaColors.marble).copyWith(fontStyle: FontStyle.italic)),
        const SizedBox(height: 6),
        Text('— $author', style: ArenaText.label(size: 10, color: ArenaColors.marble.withValues(alpha: 0.5))),
      ]),
    );
  }
}

/// Zwei gegenläufig kreisende Bögen um die Spielerzahl.
class OrbitPainter extends CustomPainter {
  OrbitPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
        c,
        r - 30,
        Paint()
          ..shader = RadialGradient(colors: [ArenaColors.gold.withValues(alpha: 0.18), Colors.transparent])
              .createShader(Rect.fromCircle(center: c, radius: r - 30)));

    void arc(double radius, double start, double sweep, Color color, double width) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: radius), start, sweep, false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round
            ..color = color
            ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3));
    }

    final a = t * 2 * math.pi;
    canvas.drawCircle(
        c,
        r - 6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = ArenaColors.marble.withValues(alpha: 0.1));
    arc(r - 6, a, math.pi * 0.6, ArenaColors.gold, 4);
    arc(r - 6, a + math.pi, math.pi * 0.35, ArenaColors.goldGlow, 4);
    arc(r - 18, -a * 1.5, math.pi * 0.45, ArenaColors.laurel, 3);
    arc(r - 18, -a * 1.5 + math.pi, math.pi * 0.2, ArenaColors.laurel.withValues(alpha: 0.6), 3);
  }

  @override
  bool shouldRepaint(OrbitPainter old) => old.t != t;
}
