import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../data/api.dart';
import '../../theme/arena.dart';
import '../../util.dart';
import '../../widgets/arena_widgets.dart';
import '../../widgets/report_dialog.dart';
import 'common.dart';

/// Abstimmung als Karten-Pager statt Feed: ein Vorschlag im Fokus, Wischen zum nächsten.
class VoteView extends StatefulWidget {
  const VoteView({super.key, required this.branch, required this.blocks, required this.timer, required this.onError});
  final Json branch;
  final List<Json>? blocks;
  final Widget timer;
  final void Function(Object) onError;

  @override
  State<VoteView> createState() => _VoteViewState();
}

class _VoteViewState extends State<VoteView> {
  String? _myVote;
  final _page = PageController(viewportFraction: 0.8);
  int _index = 0;

  @override
  void initState() {
    super.initState();
    Api.myVote(widget.branch['id'] as String, widget.branch['round'] as int).then((v) {
      if (mounted) setState(() => _myVote = v['block_id']);
    });
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _vote(String blockId) async {
    try {
      await Api.castVote(widget.branch['id'] as String, blockId);
      HapticFeedback.heavyImpact();
      if (mounted) setState(() => _myVote = blockId);
    } catch (e) {
      widget.onError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.branch['round'] as int;
    final raw = (widget.blocks ?? [])
        .where((b) => b['round'] == round && b['status'] == 'proposed' && b['blocked'] != true)
        .where((b) => !Api.blockedIds.contains(b['author_id']))
        .toList();
    return Column(children: [
      PhaseHeader(
        round: round,
        title: 'VOTE',
        subtitle: _myVote == null ? 'Read every proposal, then choose one' : 'Vote cast. You can still change it.',
        timer: widget.timer,
      ),
      Expanded(child: raw.isEmpty ? const Center(child: CircularProgressIndicator()) : _cards(raw, round)),
    ]);
  }

  Widget _cards(List<Json> raw, int round) {
    final cards = seededShuffle(raw, '$myId-${widget.branch['id']}-$round');
    return Row(children: [
      Expanded(
        child: PageView.builder(
          controller: _page,
          scrollDirection: Axis.vertical,
          onPageChanged: (i) => setState(() => _index = i),
          itemCount: cards.length,
          itemBuilder: (_, i) => AnimatedScale(
            scale: i == _index ? 1 : 0.92,
            duration: const Duration(milliseconds: 250),
            child: AnimatedOpacity(
              opacity: i == _index ? 1 : 0.5,
              duration: const Duration(milliseconds: 250),
              child: _VoteCard(
                block: cards[i],
                selected: _myVote == cards[i]['id'],
                onVote: () => _vote(cards[i]['id'] as String),
                onBlocked: () => setState(() {}),
              ),
            ),
          ),
        ),
      ),
      // Seitenanzeige: ein Punkt je Vorschlag, der eigene Stimmpunkt in Gold.
      Padding(
        padding: const EdgeInsets.only(right: 14, left: 4),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < cards.length; i++)
            GestureDetector(
              onTap: () => _page.animateToPage(i, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(vertical: 4),
                width: 8,
                height: i == _index ? 26 : 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: _myVote == cards[i]['id']
                      ? ArenaColors.goldGlow
                      : ArenaColors.marble.withValues(alpha: i == _index ? 0.8 : 0.25),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Text('${_index + 1}/${cards.length}', style: ArenaText.label(size: 10, color: ArenaColors.marble.withValues(alpha: 0.6))),
        ]),
      ),
    ]);
  }
}

class _VoteCard extends StatelessWidget {
  const _VoteCard({required this.block, required this.selected, required this.onVote, required this.onBlocked});
  final Json block;
  final VoidCallback onBlocked;
  final bool selected;
  final VoidCallback onVote;

  @override
  Widget build(BuildContext context) {
    final isMine = block['author_id'] == myId;
    final none = block['is_none'] == true;
    final textColor = none ? ArenaColors.marble : ArenaColors.ink;

    final card = Container(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
      decoration: none
          ? stoneDecoration(border: selected ? ArenaColors.gold : null, radius: 24)
          : BoxDecoration(
              gradient: marbleGradient,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: selected ? ArenaColors.gold : ArenaColors.marbleShade, width: selected ? 3.5 : 1.5),
              boxShadow: [
                BoxShadow(
                  color: (selected ? ArenaColors.goldGlow : Colors.black).withValues(alpha: selected ? 0.55 : 0.3),
                  blurRadius: selected ? 30 : 16,
                ),
              ],
            ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Text(
                none ? 'None of these.\nLet’s discuss this step again.' : block['body'] as String,
                textAlign: none ? TextAlign.center : TextAlign.start,
                style: none
                    ? ArenaText.heading(size: 20, color: textColor.withValues(alpha: 0.8))
                    : ArenaText.body(size: 19, color: textColor).copyWith(height: 1.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          if (!none && !isMine)
            ContentActionsButton(
              blockId: block['id'] as String,
              color: textColor.withValues(alpha: 0.5),
              size: 22,
              onBlocked: onBlocked,
            ),
          const Spacer(),
          if (isMine)
            Text('YOUR PROPOSAL', style: ArenaText.label(size: 11, color: ArenaColors.inkSoft))
          else if (selected)
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_circle, color: ArenaColors.goldDeep),
              const SizedBox(width: 6),
              Text('YOUR VOTE', style: ArenaText.label(size: 13, color: none ? ArenaColors.gold : ArenaColors.goldDeep)),
            ])
          else
            GoldButton(label: 'VOTE', icon: Icons.how_to_vote_outlined, onPressed: onVote),
        ]),
      ]),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: selected
              ? card.animate(key: const ValueKey('selected')).scaleXY(begin: 1.04, end: 1, duration: 350.ms, curve: Curves.easeOutBack)
              : card,
        ),
        if (selected)
          const Positioned(top: -10, right: 20, child: Ribbon(text: 'CHOSEN', color: ArenaColors.gold, textColor: ArenaColors.ink))
              .animate()
              .scale(begin: const Offset(0.4, 0.4), curve: Curves.elasticOut, duration: 700.ms),
      ]),
    );
  }
}
