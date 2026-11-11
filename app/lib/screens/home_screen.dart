import 'package:flutter/material.dart';

import '../data/api.dart';
import 'create_table_screen.dart';
import 'table_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<List<Map<String, dynamic>>>> _data = _load();

  Future<List<List<Map<String, dynamic>>>> _load() => Future.wait([Api.myBranches(), Api.publicTables()]);

  void _refresh() => setState(() => _data = _load());

  void _open(String branchId) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => TableScreen(branchId: branchId)));
    _refresh();
  }

  Future<void> _join([String? presetCode]) async {
    final code = presetCode ?? await _askCode();
    if (code == null || code.trim().isEmpty) return;
    try {
      _open(await Api.joinTable(code));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<String?> _askCode() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Join a table'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Code'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Join')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Roundtable'), actions: [
        IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final id = await Navigator.push<String>(
              context, MaterialPageRoute(builder: (_) => const CreateTableScreen()));
          if (id != null) _open(id);
        },
        icon: const Icon(Icons.add),
        label: const Text('New table'),
      ),
      body: FutureBuilder(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final mine = snap.data![0];
          final public = snap.data![1];
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
            OutlinedButton.icon(
                onPressed: _join, icon: const Icon(Icons.login), label: const Text('Join with code')),
            const SizedBox(height: 16),
            Text('My tables', style: Theme.of(context).textTheme.titleMedium),
            if (mine.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Nothing yet.')),
            for (final m in mine) _branchTile(m['branches'] as Map<String, dynamic>),
            const SizedBox(height: 16),
            Text('Public tables', style: Theme.of(context).textTheme.titleMedium),
            if (public.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No public tables.')),
            for (final t in public)
              ListTile(
                title: Text(t['title'] as String),
                subtitle: Text('Starts with ${t['min_players']} players'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _join(t['join_code'] as String),
              ),
          ]);
        },
      ),
    );
  }

  Widget _branchTile(Map<String, dynamic> b) {
    final table = b['tables'] as Map<String, dynamic>;
    final fork = b['origin_block_id'] != null;
    return ListTile(
      leading: Icon(fork ? Icons.call_split : Icons.forum_outlined),
      title: Text(table['title'] as String),
      subtitle: Text('${fork ? 'Fork · ' : ''}${b['phase']} · round ${b['round']} · code ${table['join_code']}'),
      onTap: () => _open(b['id'] as String),
    );
  }
}
