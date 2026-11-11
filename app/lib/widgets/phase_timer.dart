import 'dart:async';

import 'package:flutter/material.dart';

import '../util.dart';

/// Zeigt den Countdown bis [endsAt]. Läuft er ab, wird [onExpired] (alle paar Sekunden) aufgerufen,
/// damit der Server den Phasenwechsel ausführt, auch wenn gerade kein Cron-Lauf stattfand.
class PhaseTimer extends StatefulWidget {
  const PhaseTimer({super.key, required this.endsAt, required this.onExpired});

  final DateTime? endsAt;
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
    final left = end.difference(DateTime.now());
    return Chip(
      avatar: const Icon(Icons.timer_outlined, size: 18),
      label: Text(formatCountdown(left), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
    );
  }
}
