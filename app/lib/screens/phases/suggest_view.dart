import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../data/api.dart';
import '../../theme/arena.dart';
import '../../widgets/arena_widgets.dart';
import 'common.dart';

/// Vorschlagsphase: jeder schreibt einen Vorschlag, der bis zur Abstimmung versiegelt bleibt.
class SuggestView extends StatefulWidget {
  const SuggestView({
    super.key,
    required this.branch,
    required this.blocks,
    required this.timer,
    required this.onError,
    required this.onSubmitted,
  });
  final Json branch;
  final Future<void> Function() onSubmitted;
  final List<Json>? blocks;
  final Widget timer;
  final void Function(Object) onError;

  @override
  State<SuggestView> createState() => _SuggestViewState();
}

class _SuggestViewState extends State<SuggestView> {
  final _c = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (_c.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await Api.submitBlock(widget.branch['id'] as String, _c.text);
      await widget.onSubmitted();
    } catch (e) {
      widget.onError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.branch['round'] as int;
    final mine = (widget.blocks ?? [])
        .where((b) => b['author_id'] == myId && b['round'] == round && b['is_none'] != true)
        .firstOrNull;
    return Column(children: [
      PhaseHeader(round: round, title: 'PROPOSE', subtitle: 'One proposal each, sealed until the vote', timer: widget.timer),
      PositionCard(branch: widget.branch),
      Expanded(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: mine != null ? _Sealed(key: const ValueKey('sealed'), body: mine['body'] as String) : _composer(),
        ),
      ),
    ]);
  }

  Widget _composer() => Padding(
        key: const ValueKey('composer'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(children: [
          Expanded(
            child: TextField(
              controller: _c,
              maxLines: null,
              expands: true,
              maxLength: 2000,
              textAlignVertical: TextAlignVertical.top,
              style: ArenaText.body(size: 16, color: ArenaColors.marble),
              decoration: const InputDecoration(
                hintText: 'Build on where we stand. If you have nothing to add, you can stay silent.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          GoldButton(label: 'SEAL MY PROPOSAL', icon: Icons.edit_note, busy: _busy, onPressed: _submit),
        ]),
      );
}

/// Bestätigung mit Wachssiegel, nachdem der eigene Vorschlag eingereicht ist.
class _Sealed extends StatelessWidget {
  const _Sealed({super.key, required this.body});
  final String body;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(colors: [Color(0xFFE8876A), ArenaColors.terracotta, Color(0xFF8E3F24)]),
                  border: Border.all(color: const Color(0xFF8E3F24), width: 4),
                  boxShadow: [BoxShadow(color: ArenaColors.terracotta.withValues(alpha: 0.5), blurRadius: 24)],
                ),
                child: const Icon(Icons.spa, size: 44, color: Color(0xFFFFE2D6)),
              )
                  .animate()
                  .scale(begin: const Offset(2.2, 2.2), duration: 500.ms, curve: Curves.easeInCubic)
                  .fadeIn(duration: 200.ms)
                  .then()
                  .shake(hz: 3, rotation: 0.04, duration: 300.ms),
              const SizedBox(height: 18),
              Text('SEALED', style: ArenaText.heading(size: 26, weight: FontWeight.w900)),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: marbleDecoration(accent: ArenaColors.terracotta, radius: 16),
                child: Text(body, style: ArenaText.body(size: 15)),
              ).animate().fadeIn(delay: 400.ms, duration: 400.ms).slideY(begin: 0.1),
              const SizedBox(height: 20),
              Text('Waiting for the other philosophers…',
                      style: ArenaText.body(size: 14, color: ArenaColors.marble.withValues(alpha: 0.7)))
                  .animate(onPlay: (c) => c.repeat())
                  .shimmer(duration: 2000.ms, color: ArenaColors.goldGlow),
            ]),
          ),
        ),
      );
}
