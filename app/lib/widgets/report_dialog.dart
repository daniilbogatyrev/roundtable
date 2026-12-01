import 'package:flutter/material.dart';

import '../data/api.dart';

Future<void> reportBlockDialog(BuildContext context, String blockId) async {
  final c = TextEditingController();
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Report this block'),
      content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Reason')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Report')),
      ],
    ),
  );
  if (reason == null || reason.trim().isEmpty) return;
  await Api.reportBlock(blockId, reason);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thanks, we will review it.')));
  }
}

/// Fahnen-Knopf an einem Beitrag: melden oder den Autor blockieren. Blockierte Spieler
/// sieht man nicht mehr und wird nicht mehr mit ihnen an einen Table gelost.
class ContentActionsButton extends StatelessWidget {
  const ContentActionsButton({super.key, required this.blockId, this.color, this.size = 18, this.onBlocked});
  final String blockId;
  final Color? color;
  final double size;
  final VoidCallback? onBlocked;

  Future<void> _block(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Block this player?'),
        content: const Text(
            'You will no longer see their proposals and will not be matched with them again. You can undo this in your profile.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('BLOCK')),
        ],
      ),
    );
    if (ok != true) return;
    await Api.blockAuthor(blockId);
    onBlocked?.call();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Player blocked.')));
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'Report or block',
        icon: Icon(Icons.flag_outlined, size: size, color: color),
        onSelected: (v) => v == 'report' ? reportBlockDialog(context, blockId) : _block(context),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'report', child: Text('Report this proposal')),
          PopupMenuItem(value: 'block', child: Text('Block this player')),
        ],
      );
}
