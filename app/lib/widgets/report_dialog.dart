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
