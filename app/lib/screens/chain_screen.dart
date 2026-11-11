import 'package:flutter/material.dart';

import '../data/api.dart';
import '../widgets/report_dialog.dart';

/// Die Kette eines Branches als Zeitleiste vom ersten bis zum neuesten Block.
class ChainScreen extends StatelessWidget {
  const ChainScreen({super.key, required this.branchId});
  final String branchId;

  Future<(List<Map<String, dynamic>>, Map<String, String>)> _load() async {
    final blocks = (await Api.chain(branchId)).reversed.toList();
    final names = await Api.names(blocks.map((b) => b['author_id']).whereType<String>());
    return (blocks, names);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chain')),
      body: FutureBuilder(
        future: _load(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (blocks, names) = snap.data!;
          if (blocks.isEmpty) return const Center(child: Text('No blocks yet.'));
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: blocks.length,
            itemBuilder: (_, i) => _ChainBlock(
              block: blocks[i],
              author: names[blocks[i]['author_id']] ?? '?',
              index: i + 1,
              last: i == blocks.length - 1,
            ),
          );
        },
      ),
    );
  }
}

class _ChainBlock extends StatelessWidget {
  const _ChainBlock({required this.block, required this.author, required this.index, required this.last});
  final Map<String, dynamic> block;
  final String author;
  final int index;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 36,
          child: Column(children: [
            CircleAvatar(radius: 14, child: Text('$index', style: const TextStyle(fontSize: 12))),
            if (!last) Expanded(child: Container(width: 2, color: cs.outlineVariant)),
          ]),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(block['body'] as String, style: const TextStyle(fontSize: 16, height: 1.4)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                        child: Text('$author · ${block['votes_count']} votes',
                            style: Theme.of(context).textTheme.bodySmall)),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Report',
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      onPressed: () => reportBlockDialog(context, block['id'] as String),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
