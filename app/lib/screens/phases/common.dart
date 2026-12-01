import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../data/api.dart';
import '../../theme/arena.dart';
import '../../util.dart';
import '../../widgets/arena_widgets.dart';

typedef Json = Map<String, dynamic>;

/// Kopf einer Phase: Runde, Titel, Untertitel und Countdown-Ring.
class PhaseHeader extends StatelessWidget {
  const PhaseHeader({super.key, required this.round, required this.title, required this.subtitle, required this.timer});
  final int round;
  final String title, subtitle;
  final Widget timer;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 16, 12),
        child: Row(children: [
          RoundBadge(round: round, size: 13),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: ArenaText.heading(size: 24, weight: FontWeight.w900)),
              Text(subtitle, style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.65))),
            ]),
          ),
          timer,
        ]),
      ).animate().fadeIn(duration: 300.ms).slideX(begin: -0.05);
}

/// Wo der Strang gerade steht: der letzte gewählte Block (die "Ground Truth so far").
class PositionCard extends StatelessWidget {
  const PositionCard({super.key, required this.branch});
  final Json branch;

  @override
  Widget build(BuildContext context) {
    if (branch['head_block_id'] == null) return const SizedBox.shrink();
    return FutureBuilder(
      key: ValueKey(branch['head_block_id']),
      future: Api.chain(branch['id'] as String),
      builder: (context, snap) {
        final chain = snap.data;
        if (chain == null || chain.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: marbleDecoration(radius: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.spa, size: 14, color: ArenaColors.goldDeep),
              const SizedBox(width: 6),
              Text('WHERE WE STAND · STEP ${romanNumeral(chain.length)}',
                  style: ArenaText.label(size: 10, color: ArenaColors.goldDeep)),
            ]),
            const SizedBox(height: 6),
            Text(chain.first['body'] as String,
                maxLines: 4, overflow: TextOverflow.ellipsis, style: ArenaText.body(size: 14)),
          ]),
        ).animate().fadeIn(duration: 350.ms).slideY(begin: -0.1);
      },
    );
  }
}
