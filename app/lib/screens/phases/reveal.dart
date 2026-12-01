import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../theme/arena.dart';
import '../../util.dart';

/// Vollbild-Enthüllung der Frage, wenn ein Table startet oder man in eine Partie fällt.
class QuestionReveal extends StatefulWidget {
  const QuestionReveal({super.key, required this.question, required this.round, required this.phase, required this.onDone});
  final String question;
  final int round;
  final String phase;
  final VoidCallback onDone;

  @override
  State<QuestionReveal> createState() => _QuestionRevealState();
}

class _QuestionRevealState extends State<QuestionReveal> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
    _t = Timer(const Duration(milliseconds: 5000), widget.onDone);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  String get _call => switch (widget.phase) {
        'voting' => 'THE VOTE IS ON',
        'forking' => 'A WINNER HAS BEEN CHOSEN',
        _ => 'PROPOSE YOUR ANSWER',
      };

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        onTap: widget.onDone,
        child: Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 0.9,
              colors: [ArenaColors.nightHigh.withValues(alpha: 0.97), ArenaColors.night.withValues(alpha: 0.99)],
            ),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('ROUND ${romanNumeral(widget.round)}', style: ArenaText.label(size: 16))
                  .animate()
                  .fadeIn(delay: 200.ms, duration: 400.ms)
                  .scaleXY(begin: 1.6, curve: Curves.easeOutCubic, duration: 500.ms),
              const SizedBox(height: 14),
              Container(
                height: 2,
                width: 240,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [Colors.transparent, ArenaColors.goldGlow, Colors.transparent]),
                ),
              ).animate().scaleX(begin: 0, delay: 500.ms, duration: 600.ms, curve: Curves.easeOutCubic),
              const SizedBox(height: 28),
              Text('THE QUESTION IS', style: ArenaText.label(size: 12, color: ArenaColors.marble.withValues(alpha: 0.6)))
                  .animate()
                  .fadeIn(delay: 900.ms, duration: 400.ms),
              const SizedBox(height: 18),
              Text(widget.question,
                      textAlign: TextAlign.center, style: ArenaText.heading(size: 34, weight: FontWeight.w800))
                  .animate()
                  .fadeIn(delay: 1300.ms, duration: 800.ms)
                  .blur(begin: const Offset(14, 14), end: Offset.zero, delay: 1300.ms, duration: 800.ms)
                  .scaleXY(begin: 1.12, end: 1, delay: 1300.ms, duration: 900.ms, curve: Curves.easeOutCubic)
                  .then(delay: 200.ms)
                  .shimmer(duration: 1400.ms, color: ArenaColors.goldGlow),
              const SizedBox(height: 40),
              Text(_call, style: ArenaText.label(size: 14, color: ArenaColors.goldGlow))
                  .animate()
                  .fadeIn(delay: 2800.ms, duration: 400.ms)
                  .slideY(begin: 0.6, curve: Curves.easeOutBack)
                  .then()
                  .shimmer(duration: 1000.ms),
            ]),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 250.ms).then(delay: 4250.ms).fadeOut(duration: 450.ms);
  }
}

/// Band, das beim Phasenwechsel quer über den Bildschirm fegt ("THE VOTE").
class PhaseBanner extends StatefulWidget {
  const PhaseBanner({super.key, required this.title, required this.subtitle, required this.onDone});
  final String title;
  final String subtitle;
  final VoidCallback onDone;

  /// Passendes Banner für den Wechsel in [phase] (Runde [round]); null, wenn keins nötig ist.
  static ({String title, String subtitle})? forPhase(String phase, int round) => switch (phase) {
        'suggesting' => (title: 'ROUND ${romanNumeral(round)}', subtitle: 'Propose the next step'),
        'voting' => (title: 'THE VOTE', subtitle: 'Read every proposal, then choose one'),
        'forking' => (title: 'THE TABLE HAS SPOKEN', subtitle: 'A proposal was chosen'),
        'closed' => (title: 'THE TABLE RESTS', subtitle: 'The discussion has ended'),
        _ => null,
      };

  @override
  State<PhaseBanner> createState() => _PhaseBannerState();
}

class _PhaseBannerState extends State<PhaseBanner> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
    _t = Timer(const Duration(milliseconds: 2300), widget.onDone);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final band = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          ArenaColors.night.withValues(alpha: 0),
          ArenaColors.nightHigh.withValues(alpha: 0.97),
          ArenaColors.nightHigh.withValues(alpha: 0.97),
          ArenaColors.night.withValues(alpha: 0),
        ], stops: const [0, 0.15, 0.85, 1]),
        border: const Border.symmetric(horizontal: BorderSide(color: ArenaColors.gold, width: 2)),
        boxShadow: [BoxShadow(color: ArenaColors.goldGlow.withValues(alpha: 0.25), blurRadius: 40)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.title,
            textAlign: TextAlign.center, style: ArenaText.heading(size: 34, color: ArenaColors.goldGlow, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text(widget.subtitle,
            textAlign: TextAlign.center, style: ArenaText.body(size: 15, color: ArenaColors.marble.withValues(alpha: 0.8))),
      ]),
    )
        .animate()
        .slideX(begin: -1.1, end: 0, duration: 450.ms, curve: Curves.easeOutCubic)
        .then(delay: 1300.ms)
        .slideX(begin: 0, end: 1.1, duration: 400.ms, curve: Curves.easeInCubic);

    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        onTap: widget.onDone,
        child: Container(
          color: ArenaColors.night.withValues(alpha: 0.55),
          alignment: Alignment.center,
          child: band,
        ).animate().fadeIn(duration: 200.ms).then(delay: 1750.ms).fadeOut(duration: 300.ms),
      ),
    );
  }
}
