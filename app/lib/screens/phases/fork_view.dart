import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../data/api.dart';
import '../../theme/arena.dart';
import '../../widgets/arena_widgets.dart';
import 'common.dart';

/// Ergebnis der Runde: der Gewinner in Gold. Wer für eine unterlegene Idee gestimmt hat,
/// kann ihr in einen Fork folgen.
class ForkView extends StatefulWidget {
  const ForkView({super.key, required this.branch, required this.blocks, required this.timer, required this.onError});
  final Json branch;
  final List<Json>? blocks;
  final Widget timer;
  final void Function(Object) onError;

  @override
  State<ForkView> createState() => _ForkViewState();
}

class _ForkViewState extends State<ForkView> {
  String? _choice;
  String? _myVote;

  @override
  void initState() {
    super.initState();
    final id = widget.branch['id'] as String, round = widget.branch['round'] as int;
    Api.myVote(id, round).then((v) => mounted ? setState(() => _myVote = v['block_id']) : null);
    Api.myForkChoice(id, round).then((v) => mounted ? setState(() => _choice = v) : null);
  }

  Future<void> _follow(String blockId) async {
    try {
      await Api.joinFork(widget.branch['id'] as String, blockId);
      setState(() => _choice = blockId);
    } catch (e) {
      widget.onError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.branch['round'] as int;
    final all = (widget.blocks ?? []).where((b) => b['round'] == round && b['is_none'] != true).toList()
      ..sort((a, b) => (b['votes_count'] as int).compareTo(a['votes_count'] as int));
    final winner = all.where((b) => b['status'] == 'winner').firstOrNull;
    final others = all.where((b) => b['status'] != 'winner').toList();

    return Column(children: [
      PhaseHeader(round: round, title: 'RESULT', subtitle: 'Two or more can follow a losing idea into a fork', timer: widget.timer),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          if (winner != null) _WinnerCard(block: winner),
          if (others.isNotEmpty) const SectionTitle('THE OTHER PATHS'),
          for (final (i, b) in others.indexed)
            _PathCard(
              block: b,
              canFollow: b['status'] == 'proposed' && _myVote == b['id'],
              following: _choice == b['id'],
              onFollow: () => _follow(b['id'] as String),
            ).animate(delay: (500 + 100 * i).ms).fadeIn(duration: 300.ms).slideX(begin: 0.08),
        ]),
      ),
    ]);
  }
}

class _WinnerCard extends StatelessWidget {
  const _WinnerCard({required this.block});
  final Json block;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        decoration: BoxDecoration(
          gradient: goldGradient,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: ArenaColors.marble, width: 2.5),
          boxShadow: [BoxShadow(color: ArenaColors.goldGlow.withValues(alpha: 0.5), blurRadius: 32, spreadRadius: 2)],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.emoji_events_outlined, color: ArenaColors.ink),
            const SizedBox(width: 8),
            Text('CHOSEN BY THE TABLE', style: ArenaText.label(size: 12, color: ArenaColors.ink)),
            const Spacer(),
            VoteCount(votes: block['votes_count'] as int, color: ArenaColors.ink, size: 14),
          ]),
          const SizedBox(height: 12),
          Text(block['body'] as String, style: ArenaText.body(size: 17, weight: FontWeight.w600)),
        ]),
      )
          .animate()
          .scale(begin: const Offset(0.7, 0.7), curve: Curves.easeOutBack, duration: 600.ms)
          .fadeIn(duration: 300.ms)
          .then()
          .shimmer(duration: 1400.ms, color: Colors.white);
}

class _PathCard extends StatelessWidget {
  const _PathCard({required this.block, required this.canFollow, required this.following, required this.onFollow});
  final Json block;
  final bool canFollow;
  final bool following;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: stoneDecoration(border: following ? ArenaColors.terracotta : null),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            VoteCount(votes: block['votes_count'] as int, color: ArenaColors.marble.withValues(alpha: 0.6)),
            const Spacer(),
            if (following) const Ribbon(text: 'YOU FOLLOW THIS FORK', color: ArenaColors.terracotta),
          ]),
          const SizedBox(height: 8),
          Text(block['body'] as String, style: ArenaText.body(size: 15, color: ArenaColors.marble.withValues(alpha: 0.85))),
          if (canFollow && !following) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: ArenaPill(
                label: 'FOLLOW INTO A FORK',
                icon: Icons.call_split,
                color: ArenaColors.terracotta,
                onPressed: onFollow,
              ),
            ),
          ],
        ]),
      );
}
