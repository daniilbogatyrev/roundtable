import 'package:flutter/material.dart';

import '../data/api.dart';

class CreateTableScreen extends StatefulWidget {
  const CreateTableScreen({super.key});

  @override
  State<CreateTableScreen> createState() => _CreateTableScreenState();
}

class _CreateTableScreenState extends State<CreateTableScreen> {
  final _title = TextEditingController();
  final _rules = TextEditingController();
  double _suggestMin = 5, _voteMin = 10, _players = 3;
  bool _public = false, _busy = false;

  Future<void> _create() async {
    if (_title.text.trim().length < 3) return;
    setState(() => _busy = true);
    try {
      final id = await Api.createTable(
        title: _title.text,
        rules: _rules.text,
        suggestionSecs: (_suggestMin * 60).round(),
        votingSecs: (_voteMin * 60).round(),
        minPlayers: _players.round(),
        isPublic: _public,
      );
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      setState(() => _busy = false);
    }
  }

  Widget _slider(String label, double v, double min, double max, String unit, ValueChanged<double> f) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$label: ${v.round()} $unit'),
        Slider(value: v, min: min, max: max, divisions: (max - min).round(), onChanged: f),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New table')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            controller: _title,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Topic / question', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(
            controller: _rules,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Rules (optional)', border: OutlineInputBorder())),
        const SizedBox(height: 16),
        _slider('Suggestion time', _suggestMin, 1, 60, 'min', (v) => setState(() => _suggestMin = v)),
        _slider('Voting time', _voteMin, 1, 60, 'min', (v) => setState(() => _voteMin = v)),
        _slider('Players needed to start', _players, 2, 20, 'players', (v) => setState(() => _players = v)),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Public'),
            subtitle: const Text('Listed so anyone can join'),
            value: _public,
            onChanged: (v) => setState(() => _public = v)),
        const SizedBox(height: 8),
        FilledButton(onPressed: _busy ? null : _create, child: const Text('Open table')),
      ]),
    );
  }
}
