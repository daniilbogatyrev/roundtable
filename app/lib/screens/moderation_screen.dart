import 'package:flutter/material.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../widgets/arena_widgets.dart';

/// Moderations-Warteschlange (nur für Admins): gemeldete Beiträge entfernen, Autoren sperren
/// oder Meldungen verwerfen. Admin wird man per SQL: update profiles set is_admin = true …
class ModerationScreen extends StatefulWidget {
  const ModerationScreen({super.key});

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  late Future<List<Map<String, dynamic>>> _queue = Api.moderationQueue();
  final _busy = <String>{};

  void _reload() => setState(() => _queue = Api.moderationQueue());

  Future<void> _act(String blockId, String action) async {
    if (action == 'ban') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remove and suspend?'),
          content: const Text('The text is replaced and the author can no longer play until unbanned.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('SUSPEND')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy.add(blockId));
    try {
      await Api.moderate(blockId, action);
      _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy.remove(blockId));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text('MODERATION'),
          actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh))],
        ),
        body: ArenaBackground(
          child: SafeArea(
            child: FutureBuilder(
              future: _queue,
              builder: (context, snap) {
                if (snap.hasError) return ArenaNotice(icon: Icons.error_outline, title: 'Error', text: '${snap.error}');
                final items = snap.data;
                if (items == null) return const Center(child: CircularProgressIndicator());
                if (items.isEmpty) {
                  return const ArenaNotice(icon: Icons.verified_outlined, title: 'Nothing to review', text: 'No open reports.');
                }
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(padding: const EdgeInsets.all(20), children: [
                      for (final r in items) _item(r),
                    ]),
                  ),
                );
              },
            ),
          ),
        ),
      );

  Widget _item(Map<String, dynamic> r) {
    final id = r['block_id'] as String;
    final dim = ArenaColors.marble.withValues(alpha: 0.6);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: stoneDecoration(border: ArenaColors.terracotta.withValues(alpha: 0.6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('${r['reports']} REPORT${r['reports'] == 1 ? '' : 'S'}',
              style: ArenaText.label(size: 11, color: ArenaColors.terracotta)),
          const Spacer(),
          Text('@${r['author_name'] ?? 'deleted'}${r['author_banned'] == true ? ' · suspended' : ''}',
              style: ArenaText.body(size: 12, color: dim)),
        ]),
        const SizedBox(height: 4),
        Text('At: ${r['table_title']}', style: ArenaText.body(size: 12, color: dim)),
        const SizedBox(height: 10),
        SelectableText(r['body'] as String, style: ArenaText.body(size: 15, color: ArenaColors.marble)),
        const SizedBox(height: 10),
        Text('Reasons: ${(r['reasons'] as List).join(' · ')}', style: ArenaText.body(size: 12, color: dim)),
        const SizedBox(height: 12),
        if (_busy.contains(id))
          const LinearProgressIndicator()
        else
          Wrap(spacing: 10, runSpacing: 10, children: [
            ArenaPill(label: 'REMOVE', icon: Icons.delete_outline, onPressed: () => _act(id, 'remove')),
            ArenaPill(
              label: 'REMOVE + SUSPEND',
              icon: Icons.gavel,
              color: ArenaColors.terracotta,
              onPressed: r['author_id'] == null ? null : () => _act(id, 'ban'),
            ),
            ArenaPill(
              label: 'DISMISS',
              icon: Icons.check,
              color: ArenaColors.laurel,
              onPressed: () => _act(id, 'dismiss'),
            ),
          ]),
      ]),
    );
  }
}
