import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../data/api.dart';
import '../../theme/arena.dart';
import '../../widgets/arena_widgets.dart';
import '../../widgets/report_dialog.dart';
import 'common.dart';
import 'vote_deck.dart';

/// Abstimmung als Kartendeck statt Feed: Ein Vorschlag liegt groß in der Mitte, die Nachbarn
/// lugen schräg vom Rand herein, man wischt seitlich weiter. Abstimmen geht erst, wenn jede
/// Karte einmal in der Mitte lag (F1–F3, siehe vote_deck.dart).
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
  static const _fraction = 0.82;

  String? _myVote;
  final _page = PageController(viewportFraction: _fraction);
  final _focus = FocusNode(debugLabel: 'vote-deck');
  final _seen = SeenTracker();
  int _index = 0;
  bool _swiped = false; // blendet den Wisch-Hinweis aus
  bool _wasUnlocked = false;
  bool _justUnlocked = false; // kurze Feier beim Freischalten

  @override
  void initState() {
    super.initState();
    Api.myVote(widget.branch['id'] as String, widget.branch['round'] as int).then((v) {
      if (mounted && v['block_id'] != null) {
        setState(() {
          _myVote = v['block_id'];
          _wasUnlocked = true; // wer schon abgestimmt hat, braucht keine Freischalt-Animation
        });
      }
    });
    // Einladung: Das Deck "lugt" einmal kurz zur Seite, damit klar ist, dass da mehr kommt.
    Future.delayed(const Duration(milliseconds: 700), _peek);
  }

  Future<void> _peek() async {
    if (!mounted || _swiped || !_page.hasClients || _page.position.maxScrollExtent <= 0) return;
    final start = _page.offset;
    final nudge = _page.position.viewportDimension * _fraction * 0.16;
    await _page.animateTo(start + nudge, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    if (!mounted || !_page.hasClients) return;
    await _page.animateTo(start, duration: const Duration(milliseconds: 520), curve: Curves.elasticOut);
  }

  @override
  void dispose() {
    _page.dispose();
    _focus.dispose();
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

  void _goTo(int i, int count) {
    if (i < 0 || i >= count || !_page.hasClients) return;
    _page.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  void _onPage(int i, List<Json> cards) {
    setState(() {
      _index = i;
      _swiped = true;
      if (_seen.markSeen(cards[i]['id'] as String)) HapticFeedback.selectionClick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.branch['round'] as int;
    final raw = (widget.blocks ?? [])
        .where((b) => b['round'] == round && b['status'] == 'proposed' && b['blocked'] != true)
        .where((b) => !Api.blockedIds.contains(b['author_id']))
        .toList();
    final cards = orderDeck(raw, '$myId-${widget.branch['id']}-$round');

    if (cards.isNotEmpty) {
      if (_index >= cards.length) _index = cards.length - 1; // z. B. nach dem Blockieren eines Autors
      _seen.markSeen(cards[_index]['id'] as String);
    }
    final remaining = _seen.remaining(cards);
    final unlocked = cards.isNotEmpty && _seen.unlocked(cards, alreadyVoted: _myVote != null);
    if (unlocked && !_wasUnlocked) {
      _wasUnlocked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        HapticFeedback.mediumImpact();
        setState(() => _justUnlocked = true);
        Future.delayed(const Duration(milliseconds: 1600), () {
          if (mounted) setState(() => _justUnlocked = false);
        });
      });
    }

    final subtitle = _myVote != null
        ? 'Vote cast. You can still change it.'
        : unlocked
            ? 'All seen — choose one'
            : !_swiped
                ? 'Swipe through all ${cards.length} cards'
                : '$remaining left to see';

    return Column(children: [
      PhaseHeader(round: round, title: 'VOTE', subtitle: subtitle, timer: widget.timer),
      Expanded(
        child: cards.isEmpty ? const Center(child: CircularProgressIndicator()) : _deck(cards, remaining, unlocked),
      ),
      if (cards.isNotEmpty) _progress(cards),
    ]);
  }

  Widget _deck(List<Json> cards, int remaining, bool unlocked) {
    final pager = ScrollConfiguration(
      // Im Web und am Desktop soll auch die Maus das Deck ziehen können.
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      }),
      child: PageView.builder(
        controller: _page,
        onPageChanged: (i) => _onPage(i, cards),
        itemCount: cards.length,
        itemBuilder: (_, i) => AnimatedBuilder(
          animation: _page,
          builder: (context, child) {
            final page = _page.hasClients && _page.position.haveDimensions ? _page.page! : _index.toDouble();
            final d = (i - page).clamp(-1.5, 1.5);
            // Wie Karten in der Hand: Nachbarn kippen um die Unterkante weg, werden kleiner und blasser.
            return Opacity(
              opacity: (1 - 0.45 * d.abs()).clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: d * 0.07,
                alignment: Alignment.bottomCenter,
                child: Transform.scale(scale: 1 - 0.1 * d.abs(), child: child),
              ),
            );
          },
          child: _VoteCard(
            block: cards[i],
            selected: _myVote == cards[i]['id'],
            locked: !unlocked,
            remaining: remaining,
            celebrate: _justUnlocked,
            hint: !_swiped && i == 0 && cards.length > 1,
            onVote: () => _vote(cards[i]['id'] as String),
            onBlocked: () => setState(() {}),
          ),
        ),
      ),
    );

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          _goTo(_index + 1, cards.length);
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _goTo(_index - 1, cards.length);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 700) return pager;
        // Breite Bildschirme: Pfeile neben dem Deck, weil dort niemand wischt.
        Widget arrow(IconData icon, int target) => IconButton(
              iconSize: 40,
              color: ArenaColors.gold,
              disabledColor: ArenaColors.marble.withValues(alpha: 0.15),
              icon: Icon(icon),
              onPressed: target >= 0 && target < cards.length ? () => _goTo(target, cards.length) : null,
            );
        return Row(children: [
          arrow(Icons.chevron_left, _index - 1),
          Expanded(child: pager),
          arrow(Icons.chevron_right, _index + 1),
        ]);
      }),
    );
  }

  /// Ein Punkt je Karte: hohl = noch nicht gesehen, gefüllt = gesehen, Gold = eigene Stimme.
  Widget _progress(List<Json> cards) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < cards.length; i++)
            GestureDetector(
              onTap: () => _goTo(i, cards.length),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                width: i == _index ? 28 : 10,
                height: 10,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: ArenaColors.marble.withValues(alpha: 0.6), width: 1.5),
                  color: _myVote == cards[i]['id']
                      ? ArenaColors.goldGlow
                      : _seen.isSeen(cards[i]['id'] as String)
                          ? ArenaColors.marble.withValues(alpha: i == _index ? 0.9 : 0.55)
                          : Colors.transparent,
                ),
              ),
            ),
          const SizedBox(width: 10),
          Text('${_index + 1}/${cards.length}',
              style: ArenaText.label(size: 11, color: ArenaColors.marble.withValues(alpha: 0.6))),
        ]),
      );
}

class _VoteCard extends StatelessWidget {
  const _VoteCard({
    required this.block,
    required this.selected,
    required this.locked,
    required this.remaining,
    required this.celebrate,
    required this.hint,
    required this.onVote,
    required this.onBlocked,
  });
  final Json block;
  final bool selected, locked, celebrate, hint;
  final int remaining;
  final VoidCallback onVote, onBlocked;

  @override
  Widget build(BuildContext context) {
    final isMine = block['author_id'] == myId;
    final none = block['is_none'] == true;
    final textColor = none ? ArenaColors.marble : ArenaColors.ink;

    Widget action;
    if (isMine) {
      action = Text('YOUR PROPOSAL', style: ArenaText.label(size: 11, color: ArenaColors.inkSoft));
    } else if (selected) {
      action = Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.check_circle, color: ArenaColors.goldDeep),
        const SizedBox(width: 6),
        Text('YOUR VOTE', style: ArenaText.label(size: 13, color: none ? ArenaColors.gold : ArenaColors.goldDeep)),
      ]);
    } else if (locked) {
      action = GoldButton(label: '$remaining MORE TO SEE', icon: Icons.lock_outline, onPressed: null);
    } else {
      action = GoldButton(label: 'VOTE', icon: Icons.how_to_vote_outlined, onPressed: onVote, pulse: celebrate);
      if (celebrate) {
        action = action
            .animate(key: const ValueKey('unlocked'))
            .scaleXY(begin: 0.7, end: 1, duration: 600.ms, curve: Curves.elasticOut)
            .shimmer(duration: 900.ms, color: Colors.white);
      }
    }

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
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(fit: BoxFit.scaleDown, child: action),
            ),
          ),
        ]),
      ]),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: selected
              ? card.animate(key: const ValueKey('selected')).scaleXY(begin: 1.04, end: 1, duration: 350.ms, curve: Curves.easeOutBack)
              : card,
        ),
        if (selected)
          Positioned(
            top: -10,
            right: 20,
            child: const Ribbon(text: 'CHOSEN', color: ArenaColors.gold, textColor: ArenaColors.ink)
                .animate()
                .scale(begin: const Offset(0.4, 0.4), curve: Curves.elasticOut, duration: 700.ms),
          ),
        if (hint)
          Positioned(
            right: 14,
            top: 14,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('SWIPE', style: ArenaText.label(size: 11, color: ArenaColors.inkSoft)),
              const SizedBox(width: 4),
              const Icon(Icons.swipe_left_outlined, size: 20, color: ArenaColors.inkSoft),
            ])
                .animate(onPlay: (c) => c.repeat(reverse: true))
                .moveX(begin: 0, end: -10, duration: 700.ms, curve: Curves.easeInOut),
          ),
      ]),
    );
  }
}
