import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../util.dart';
import '../widgets/arena_widgets.dart';
import '../widgets/queue_widgets.dart';
import 'table_screen.dart';

/// PLAY: wartet in der Server-Warteschlange, bis das Matchmaking einen Table bildet,
/// und springt dann direkt in die Partie (mit Enthüllung der Frage).
class MatchmakingScreen extends StatefulWidget {
  const MatchmakingScreen({super.key});

  @override
  State<MatchmakingScreen> createState() => _MatchmakingScreenState();
}

class _MatchmakingScreenState extends State<MatchmakingScreen> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  final _started = DateTime.now();
  Timer? _ping;
  Timer? _clock;
  int _waiting = 1;
  bool _pinging = false;
  Object? _error;

  /// Gefundener Table und die Namen der Mitspieler (für den "MATCH FOUND"-Moment).
  String? _branchId;
  List<String> _players = const [];

  @override
  void initState() {
    super.initState();
    _start();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _start() async {
    try {
      await Api.enqueue();
      await _tick();
      _ping = Timer.periodic(const Duration(seconds: 4), (_) => _tick());
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _tick() async {
    if (_pinging || _branchId != null) return;
    _pinging = true;
    try {
      final r = await Api.queuePing();
      if (!mounted) return;
      final matched = r['matched_branch_id'] as String?;
      if (matched != null) return _onMatch(matched);
      if (r['queued'] != true) await Api.enqueue(); // z. B. nach langer Pause aus der Schlange gefallen
      setState(() {
        _waiting = (r['waiting'] as num?)?.toInt() ?? _waiting;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      _pinging = false;
    }
  }

  Future<void> _onMatch(String branchId) async {
    _ping?.cancel();
    HapticFeedback.heavyImpact();
    setState(() => _branchId = branchId);
    try {
      final ids = await Api.memberIds(branchId);
      final names = await Api.names(ids);
      if (mounted) {
        setState(() => _players = [
              for (final id in ids)
                if (id == myId) 'You' else names[id] ?? '?',
            ]);
      }
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (_, __, ___) => TableScreen(branchId: branchId, intro: true),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _ping?.cancel();
    _clock?.cancel();
    _spin.dispose();
    if (_branchId == null) Api.leaveQueue().catchError((_) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ArenaBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: _branchId == null ? _searching() : _found(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _searching() {
    final elapsed = DateTime.now().difference(_started);
    return Column(key: const ValueKey('searching'), mainAxisSize: MainAxisSize.min, children: [
      Text('FINDING YOUR TABLE', style: ArenaText.label(size: 13))
          .animate(onPlay: (c) => c.repeat())
          .shimmer(duration: 2200.ms, color: ArenaColors.goldGlow),
      const SizedBox(height: 28),
      SizedBox(
        width: 230,
        height: 230,
        child: AnimatedBuilder(
          animation: _spin,
          builder: (_, __) => CustomPaint(
            painter: OrbitPainter(_spin.value),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$_waiting', style: ArenaText.heading(size: 54, weight: FontWeight.w900)),
                Text(_waiting == 1 ? 'PHILOSOPHER\nSEARCHING' : 'PHILOSOPHERS\nSEARCHING',
                    textAlign: TextAlign.center, style: ArenaText.label(size: 10)),
                const SizedBox(height: 8),
                Text(formatCountdown(elapsed),
                    style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.55))),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      Text('A table opens with 3 to 6 players.',
          textAlign: TextAlign.center,
          style: ArenaText.body(size: 14, color: ArenaColors.marble.withValues(alpha: 0.7))),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text('Connection trouble, retrying…', style: ArenaText.body(size: 13, color: ArenaColors.terracotta)),
      ],
      const SizedBox(height: 28),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: stoneDecoration(),
        child: const QuoteCarousel(),
      ),
      const SizedBox(height: 28),
      ArenaPill(label: 'CANCEL', icon: Icons.close, onPressed: () => Navigator.pop(context)),
    ]);
  }

  Widget _found() => Column(key: const ValueKey('found'), mainAxisSize: MainAxisSize.min, children: [
        Text('MATCH FOUND', style: ArenaText.heading(size: 40, color: ArenaColors.goldGlow, weight: FontWeight.w900))
            .animate()
            .scale(begin: const Offset(1.8, 1.8), curve: Curves.easeOutBack, duration: 500.ms)
            .fadeIn(duration: 200.ms)
            .then()
            .shimmer(duration: 1200.ms),
        const SizedBox(height: 28),
        Wrap(spacing: 14, runSpacing: 14, alignment: WrapAlignment.center, children: [
          for (final (i, name) in _players.indexed)
            Column(mainAxisSize: MainAxisSize.min, children: [
              PlayerToken(name: name, me: name == 'You'),
              const SizedBox(height: 6),
              SizedBox(
                width: 64,
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: ArenaText.body(size: 11, color: ArenaColors.marble.withValues(alpha: 0.75))),
              ),
            ])
                .animate(delay: (250 + 120 * i).ms)
                .scale(begin: const Offset(0.3, 0.3), curve: Curves.elasticOut, duration: 800.ms)
                .fadeIn(duration: 200.ms),
        ]),
        const SizedBox(height: 28),
        Text('Entering the arena…', style: ArenaText.body(size: 14, color: ArenaColors.marble.withValues(alpha: 0.7))),
      ]);
}
