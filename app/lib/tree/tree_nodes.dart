import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/arena.dart';
import '../util.dart';
import '../widgets/arena_widgets.dart';
import 'tree_model.dart';

/// Karte eines Baumknotens. Füllt die Größe aus, die das Layout vorgibt.
class TreeNodeCard extends StatelessWidget {
  const TreeNodeCard({super.key, required this.node, required this.tree, required this.flow, required this.onTap});

  final TreeNode node;
  final DiscussionTree tree;

  /// Endlos laufende Animation (0..1) für Puls und Glanz.
  final Animation<double> flow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final card = switch (node.kind) {
      NodeKind.question => _QuestionCard(tree: tree),
      NodeKind.trunk || NodeKind.forkRoot || NodeKind.forkWinner => _BlockCard(node: node),
      NodeKind.deck => _DeckCard(node: node),
      NodeKind.dropped => _DroppedCard(node: node),
      NodeKind.live => _LiveCard(node: node, flow: flow),
      NodeKind.groundTruth => _TruthCard(node: node, flow: flow),
    };
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: card),
    );
  }
}

String _phaseLabel(String phase) => switch (phase) {
      'suggesting' => 'Proposing…',
      'voting' => 'Voting…',
      'forking' => 'Forking…',
      'lobby' => 'Gathering…',
      _ => phase,
    };

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.tree});
  final DiscussionTree tree;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: ArenaColors.goldGlow.withValues(alpha: 0.35), blurRadius: 30, spreadRadius: 2)],
      ),
      child: Column(children: [
        // Kapitell mit Kannelierung.
        Container(
          height: 24,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [ArenaColors.goldDeep, ArenaColors.goldGlow, ArenaColors.goldDeep]),
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(
                11, (_) => Container(width: 3, height: 14, color: ArenaColors.goldDeep.withValues(alpha: 0.7))),
          ),
        ),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            decoration: const BoxDecoration(gradient: marbleGradient),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('THE QUESTION', style: ArenaText.label(color: ArenaColors.goldDeep)),
              const SizedBox(height: 6),
              Expanded(
                child: Text(tree.title,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: ArenaText.heading(size: 18, color: ArenaColors.ink)),
              ),
            ]),
          ),
        ),
        Container(
          height: 12,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [ArenaColors.goldDeep, ArenaColors.gold, ArenaColors.goldDeep]),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(12)),
          ),
        ),
      ]),
    );
  }
}

class _BlockCard extends StatelessWidget {
  const _BlockCard({required this.node});
  final TreeNode node;

  @override
  Widget build(BuildContext context) {
    final b = node.block!;
    final accent = ArenaColors.branch(node.colorIndex);
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          decoration: BoxDecoration(
            gradient: marbleGradient,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent, width: node.mine ? 3.2 : 2.4),
            boxShadow: [
              BoxShadow(color: accent.withValues(alpha: node.mine ? 0.55 : 0.3), blurRadius: node.mine ? 24 : 16),
            ],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(b.body,
                  maxLines: 4, overflow: TextOverflow.ellipsis, style: ArenaText.body(size: 13.5)),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text(b.author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArenaText.body(size: 12, color: ArenaColors.inkSoft, weight: FontWeight.w600)),
              ),
              VoteCount(votes: b.votes, color: ArenaColors.laurel),
            ]),
          ]),
        ),
      ),
      Positioned(top: -13, left: 14, child: RoundBadge(round: b.round, color: accent)),
      if (node.kind == NodeKind.forkRoot)
        Positioned(top: -12, right: 14, child: Ribbon(text: 'FORK', color: accent)),
    ]);
  }
}

class _DeckCard extends StatelessWidget {
  const _DeckCard({required this.node});
  final TreeNode node;

  @override
  Widget build(BuildContext context) {
    Widget sheet({double alpha = 0.08}) => Container(
          decoration: BoxDecoration(
            color: ArenaColors.marble.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ArenaColors.marble.withValues(alpha: 0.28)),
          ),
        );
    final n = node.blocks.length;
    return Stack(children: [
      Positioned(left: 12, right: 0, top: 0, bottom: 12, child: sheet(alpha: 0.04)),
      Positioned(left: 6, right: 6, top: 6, bottom: 6, child: sheet(alpha: 0.06)),
      Positioned(
        left: 0,
        right: 12,
        top: 12,
        bottom: 0,
        child: Container(
          decoration: BoxDecoration(
            color: ArenaColors.nightHigh.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ArenaColors.marble.withValues(alpha: 0.35)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('+$n UNCHOSEN', style: ArenaText.label(size: 12, color: ArenaColors.marble.withValues(alpha: 0.9))),
            const SizedBox(height: 4),
            Text('tap to reveal', style: ArenaText.body(size: 11, color: ArenaColors.marble.withValues(alpha: 0.55))),
          ]),
        ),
      ),
    ]);
  }
}

class _DroppedCard extends StatelessWidget {
  const _DroppedCard({required this.node});
  final TreeNode node;

  @override
  Widget build(BuildContext context) {
    final b = node.block!;
    final dim = ArenaColors.marble.withValues(alpha: 0.55);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: ArenaColors.nightHigh.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ArenaColors.marble.withValues(alpha: 0.22)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('ROUND ${romanNumeral(b.round)}', style: ArenaText.label(size: 10, color: dim)),
          const Spacer(),
          VoteCount(votes: b.votes, color: dim),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: Text(b.body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: ArenaText.body(size: 12.5, color: ArenaColors.marble.withValues(alpha: 0.78))),
        ),
        Text(b.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: ArenaText.body(size: 11, color: dim)),
      ]),
    );
  }
}

class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.node, required this.flow});
  final TreeNode node;
  final Animation<double> flow;

  @override
  Widget build(BuildContext context) {
    final br = node.branch!;
    final accent = ArenaColors.branch(node.colorIndex);
    final n = node.blocks.length;
    return AnimatedBuilder(
      animation: flow,
      builder: (context, child) {
        final pulse = 0.5 + 0.5 * math.sin(flow.value * 2 * math.pi);
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08 + 0.06 * pulse),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: accent.withValues(alpha: 0.45 + 0.5 * pulse), width: 2),
                boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.15 + 0.25 * pulse), blurRadius: 12 + 14 * pulse)],
              ),
              child: child,
            ),
          ),
          if (node.mine)
            Positioned(
              top: -12,
              right: 12,
              child: Ribbon(text: 'YOU ARE HERE', color: ArenaColors.laurel, textColor: ArenaColors.ink),
            ),
        ]);
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ROUND ${romanNumeral(br.round)}', style: ArenaText.label(color: accent)),
        const SizedBox(height: 6),
        Text(_phaseLabel(br.phase), style: ArenaText.heading(size: 18)),
        const Spacer(),
        Text(
          n == 0
              ? (br.phase == 'suggesting' ? 'Proposals are sealed' : 'The floor is open')
              : '$n proposal${n == 1 ? '' : 's'} in play',
          style: ArenaText.body(size: 12, color: ArenaColors.marble.withValues(alpha: 0.7)),
        ),
      ]),
    );
  }
}

class _TruthCard extends StatelessWidget {
  const _TruthCard({required this.node, required this.flow});
  final TreeNode node;
  final Animation<double> flow;

  @override
  Widget build(BuildContext context) {
    final b = node.block;
    return AnimatedBuilder(
      animation: flow,
      builder: (context, child) {
        final pulse = 0.5 + 0.5 * math.sin(flow.value * 2 * math.pi);
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [ArenaColors.goldGlow, ArenaColors.gold, ArenaColors.goldDeep],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ArenaColors.marble, width: 2),
            boxShadow: [
              BoxShadow(
                color: ArenaColors.goldGlow.withValues(alpha: 0.35 + 0.3 * pulse),
                blurRadius: 22 + 18 * pulse,
                spreadRadius: 2 + 4 * pulse,
              ),
            ],
          ),
          child: child,
        );
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.spa, size: 18, color: ArenaColors.ink),
          const SizedBox(width: 6),
          Text('GROUND TRUTH', style: ArenaText.label(size: 12, color: ArenaColors.ink)),
        ]),
        Text(
          b == null ? 'so far' : 'so far · after round ${romanNumeral(b.round)}',
          style: ArenaText.body(size: 11, color: ArenaColors.ink.withValues(alpha: 0.7)),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Text(
            node.synthesis ?? b?.body ?? '',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: ArenaText.body(size: 13, weight: FontWeight.w600),
          ),
        ),
        if (node.synthesis == null)
          Row(children: [
            Icon(Icons.auto_awesome, size: 12, color: ArenaColors.ink.withValues(alpha: 0.6)),
            const SizedBox(width: 4),
            Text('AI synthesis coming soon',
                style: ArenaText.body(size: 10.5, color: ArenaColors.ink.withValues(alpha: 0.6))),
          ]),
      ]),
    );
  }
}
