import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../theme/arena.dart';
import '../util.dart';

/// Nachthimmel-Hintergrund mit Sternen, auf dem alle Arena-Bildschirme liegen.
class ArenaBackground extends StatelessWidget {
  const ArenaBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(gradient: ArenaColors.background),
        child: Stack(children: [
          const Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: StarfieldPainter()))),
          Positioned.fill(child: child),
        ]),
      );
}

/// Ruhiger Sternenhimmel; deterministisch, damit er beim Neuaufbau nicht springt.
class StarfieldPainter extends CustomPainter {
  const StarfieldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(7);
    final count = math.min(500, (size.width * size.height / 9000).round());
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final o = Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height);
      final r = 0.4 + rng.nextDouble() * 1.3;
      paint.color = Colors.white.withValues(alpha: 0.08 + rng.nextDouble() * 0.35);
      canvas.drawCircle(o, r, paint);
    }
  }

  @override
  bool shouldRepaint(StarfieldPainter old) => false;
}

/// Marmorverlauf für helle Karten.
const marbleGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [ArenaColors.marble, ArenaColors.marbleShade],
);

const goldGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [ArenaColors.goldGlow, ArenaColors.gold, ArenaColors.goldDeep],
);

/// Helle Marmorkarte mit farbigem Rand und Schein.
BoxDecoration marbleDecoration({Color accent = ArenaColors.gold, bool glow = true, double radius = 18}) =>
    BoxDecoration(
      gradient: marbleGradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: accent, width: 2.4),
      boxShadow: glow ? [BoxShadow(color: accent.withValues(alpha: 0.3), blurRadius: 18)] : null,
    );

/// Dunkle, durchscheinende Steinkarte.
BoxDecoration stoneDecoration({Color? border, double radius = 18}) => BoxDecoration(
      color: ArenaColors.nightHigh.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border ?? ArenaColors.marble.withValues(alpha: 0.22)),
    );

/// Rundenabzeichen mit römischer Zahl.
class RoundBadge extends StatelessWidget {
  const RoundBadge({super.key, required this.round, this.color = ArenaColors.gold, this.size = 11});
  final int round;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * 0.9, vertical: size * 0.36),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: ArenaColors.marble, width: 2),
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)],
        ),
        child: Text(romanNumeral(round), style: ArenaText.label(size: size, color: ArenaColors.ink)),
      );
}

class Ribbon extends StatelessWidget {
  const Ribbon({super.key, required this.text, required this.color, this.textColor = ArenaColors.marble});
  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 10)],
        ),
        child: Text(text, style: ArenaText.label(size: 10, color: textColor)),
      );
}

/// Lorbeer-Stimmenzähler.
class VoteCount extends StatelessWidget {
  const VoteCount({super.key, required this.votes, this.color = ArenaColors.laurel, this.size = 12});
  final int votes;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.spa, size: size + 2, color: color),
        const SizedBox(width: 3),
        Text('$votes', style: ArenaText.body(size: size, color: color, weight: FontWeight.w700)),
      ]);
}

/// Schmaler Kapsel-Knopf mit Goldrand (sekundäre Aktionen).
class ArenaPill extends StatelessWidget {
  const ArenaPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon = false,
    this.color = ArenaColors.gold,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool trailingIcon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final i = icon == null ? null : Icon(icon, size: 16, color: color);
    final t = Text(label, style: ArenaText.label(size: 12, color: color));
    final children = <Widget>[
      if (i != null && !trailingIcon) ...[i, const SizedBox(width: 8)],
      t,
      if (i != null && trailingIcon) ...[const SizedBox(width: 8), i],
    ];
    return Opacity(
      opacity: onPressed == null ? 0.4 : 1,
      child: Material(
        color: ArenaColors.night.withValues(alpha: 0.85),
        shape: StadiumBorder(side: BorderSide(color: color, width: 1.5)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }
}

/// Großer, leuchtender Gold-Knopf für die Hauptaktion (PLAY, Abschicken, Abstimmen).
/// Gibt beim Drücken nach und vibriert kurz.
class GoldButton extends StatefulWidget {
  const GoldButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.big = false,
    this.busy = false,
    this.pulse = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool big;
  final bool busy;

  /// Atmender Schein, um den Blick auf den Knopf zu ziehen.
  final bool pulse;

  @override
  State<GoldButton> createState() => _GoldButtonState();
}

class _GoldButtonState extends State<GoldButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    final big = widget.big;
    Widget button = AnimatedScale(
      scale: _down ? 0.95 : 1,
      duration: const Duration(milliseconds: 90),
      child: AnimatedOpacity(
        opacity: enabled || widget.busy ? 1 : 0.45,
        duration: const Duration(milliseconds: 200),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: big ? 56 : 28, vertical: big ? 22 : 15),
          decoration: BoxDecoration(
            gradient: goldGradient,
            borderRadius: BorderRadius.circular(big ? 22 : 16),
            border: Border.all(color: ArenaColors.marble, width: big ? 3 : 2),
            boxShadow: [
              BoxShadow(color: ArenaColors.goldGlow.withValues(alpha: 0.45), blurRadius: big ? 30 : 16, spreadRadius: 1),
              const BoxShadow(color: ArenaColors.goldDeep, offset: Offset(0, 5)),
            ],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (widget.busy)
              SizedBox(
                width: big ? 26 : 18,
                height: big ? 26 : 18,
                child: const CircularProgressIndicator(strokeWidth: 2.5, color: ArenaColors.ink),
              )
            else ...[
              if (widget.icon != null) ...[
                Icon(widget.icon, color: ArenaColors.ink, size: big ? 30 : 20),
                SizedBox(width: big ? 12 : 8),
              ],
              Text(widget.label,
                  style: ArenaText.heading(size: big ? 32 : 16, color: ArenaColors.ink, weight: FontWeight.w900)),
            ],
          ]),
        ),
      ),
    );
    if (widget.pulse && enabled) {
      button = button
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scaleXY(begin: 1, end: 1.04, duration: 1100.ms, curve: Curves.easeInOut);
    }
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                HapticFeedback.mediumImpact();
                widget.onPressed!();
              }
            : null,
        child: button,
      ),
    );
  }
}

/// Zentrierter Hinweis mit Symbol, Text und optionaler Aktion.
class ArenaNotice extends StatelessWidget {
  const ArenaNotice({super.key, required this.icon, required this.title, this.text, this.action});
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: ArenaColors.gold)
                .animate()
                .scale(begin: const Offset(0.5, 0.5), curve: Curves.elasticOut, duration: 900.ms),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: ArenaText.heading(size: 22)),
            if (text != null) ...[
              const SizedBox(height: 10),
              Text(text!,
                  textAlign: TextAlign.center,
                  style: ArenaText.body(size: 15, color: ArenaColors.marble.withValues(alpha: 0.75))),
            ],
            if (action != null) ...[const SizedBox(height: 24), action!],
          ]).animate().fadeIn(duration: 400.ms).slideY(begin: 0.06),
        ),
      );
}

/// Abschnittsüberschrift ("YOUR TABLES") mit goldener Linie.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Row(children: [
          Text(text, style: ArenaText.label(size: 12)),
          const SizedBox(width: 12),
          Expanded(child: Container(height: 1, color: ArenaColors.gold.withValues(alpha: 0.25))),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      );
}

/// Kreisförmige Anfangsbuchstaben eines Spielers.
class PlayerToken extends StatelessWidget {
  const PlayerToken({super.key, required this.name, this.size = 52, this.color = ArenaColors.gold, this.me = false});
  final String? name;
  final double size;
  final Color color;
  final bool me;

  @override
  Widget build(BuildContext context) {
    final n = name?.trim();
    final initials = (n == null || n.isEmpty)
        ? ''
        : n.split(RegExp(r'\s+')).take(2).map((p) => p.characters.first.toUpperCase()).join();
    final filled = name != null;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: filled ? (me ? goldGradient : marbleGradient) : null,
        color: filled ? null : ArenaColors.marble.withValues(alpha: 0.05),
        border: Border.all(
          color: filled ? color : ArenaColors.marble.withValues(alpha: 0.25),
          width: filled ? 2.5 : 1.5,
        ),
        boxShadow: filled ? [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 12)] : null,
      ),
      child: filled
          ? Text(initials, style: ArenaText.heading(size: size * 0.34, color: ArenaColors.ink))
          : Icon(Icons.person_outline, size: size * 0.42, color: ArenaColors.marble.withValues(alpha: 0.25)),
    );
  }
}

/// Beschriftung und Farbe einer Phase (Karten, Kopfzeilen).
({String label, Color color, bool live}) phaseLook(String? phase) => switch (phase) {
      'lobby' => (label: 'IN QUEUE', color: ArenaColors.laurel, live: true),
      'suggesting' => (label: 'PROPOSING', color: ArenaColors.gold, live: true),
      'voting' => (label: 'VOTING', color: ArenaColors.gold, live: true),
      'forking' => (label: 'FORKING', color: ArenaColors.terracotta, live: true),
      _ => (label: 'ARCHIVED', color: ArenaColors.marble.withValues(alpha: 0.45), live: false),
    };
