import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../data/api.dart';
import '../../theme/arena.dart';
import '../../util.dart';
import '../../widgets/arena_widgets.dart';
import '../../widgets/queue_widgets.dart';
import 'common.dart';

/// Lobby als Matchmaking-Warteschlange: Spielerplätze füllen sich, bis der Table startet.
class QueueView extends StatefulWidget {
  const QueueView({
    super.key,
    required this.table,
    required this.members,
    required this.names,
    required this.isHost,
    required this.onStart,
  });
  final Json table;
  final List<Json> members;
  final Map<String, String> names;
  final bool isHost;
  final VoidCallback onStart;

  @override
  State<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends State<QueueView> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  Timer? _tick;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _seconds = DateTime.now().difference(_joinedAt).inSeconds;
      });
    });
  }

  DateTime get _joinedAt {
    for (final m in widget.members) {
      if (m['user_id'] == myId && m['joined_at'] != null) return DateTime.parse(m['joined_at'] as String).toLocal();
    }
    return DateTime.now();
  }

  @override
  void dispose() {
    _spin.dispose();
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final need = widget.table['min_players'] as int;
    final members = [...widget.members]..sort((a, b) => '${a['joined_at']}'.compareTo('${b['joined_at']}'));
    final slots = math.max(need, members.length);
    final code = widget.table['join_code'] as String;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(children: [
            Text('GATHERING PHILOSOPHERS', style: ArenaText.label(size: 13))
                .animate(onPlay: (c) => c.repeat())
                .shimmer(duration: 2200.ms, color: ArenaColors.goldGlow),
            const SizedBox(height: 24),
            SizedBox(
              width: 210,
              height: 210,
              child: AnimatedBuilder(
                animation: _spin,
                builder: (_, __) => CustomPaint(
                  painter: OrbitPainter(_spin.value),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('${members.length}/$need', style: ArenaText.heading(size: 46, weight: FontWeight.w900)),
                      Text('PLAYERS', style: ArenaText.label(size: 11)),
                      const SizedBox(height: 6),
                      Text(formatCountdown(Duration(seconds: _seconds)),
                          style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.55))),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              alignment: WrapAlignment.center,
              children: [
                for (var i = 0; i < slots; i++)
                  if (i < members.length)
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      PlayerToken(
                        name: widget.names[members[i]['user_id']] ?? '?',
                        me: members[i]['user_id'] == myId,
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 64,
                        child: Text(
                          members[i]['user_id'] == myId ? 'You' : (widget.names[members[i]['user_id']] ?? ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: ArenaText.body(size: 11, color: ArenaColors.marble.withValues(alpha: 0.7)),
                        ),
                      ),
                    ])
                        .animate(key: ValueKey(members[i]['user_id']))
                        .scale(begin: const Offset(0.3, 0.3), curve: Curves.elasticOut, duration: 800.ms)
                        .fadeIn(duration: 200.ms)
                  else
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      const PlayerToken(name: null)
                          .animate(onPlay: (c) => c.repeat(reverse: true))
                          .fade(begin: 0.4, end: 1, duration: (900 + 150 * i).ms),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 64,
                        child: Text('…',
                            textAlign: TextAlign.center,
                            style: ArenaText.body(size: 11, color: ArenaColors.marble.withValues(alpha: 0.35))),
                      ),
                    ]),
              ],
            ),
            const SizedBox(height: 28),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: stoneDecoration(),
              child: Column(children: [
                Text('THE QUESTION IS REVEALED WHEN THE TABLE STARTS',
                    textAlign: TextAlign.center, style: ArenaText.label(size: 10)),
                const SizedBox(height: 14),
                const QuoteCarousel(),
              ]),
            ),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('INVITE WITH CODE', style: ArenaText.label(size: 10, color: ArenaColors.marble.withValues(alpha: 0.6))),
              const SizedBox(width: 12),
              SelectableText(code, style: ArenaText.heading(size: 22, color: ArenaColors.gold).copyWith(letterSpacing: 6)),
              IconButton(
                tooltip: 'Copy code',
                icon: const Icon(Icons.copy, size: 18, color: ArenaColors.gold),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Code copied')));
                  }
                },
              ),
            ]),
            const SizedBox(height: 20),
            if (widget.isHost)
              GoldButton(
                label: 'START NOW',
                icon: Icons.play_arrow_rounded,
                onPressed: members.length >= 2 ? widget.onStart : null,
              )
            else
              Text('The table starts automatically at $need players.',
                  textAlign: TextAlign.center,
                  style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.55))),
          ]),
        ),
      ),
    );
  }
}
