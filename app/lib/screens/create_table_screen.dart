import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../widgets/arena_widgets.dart';

class CreateTableScreen extends StatefulWidget {
  const CreateTableScreen({super.key, this.publicByDefault = false});

  /// Vorbelegung für "Öffentlich", z. B. wenn PLAY keinen offenen Table fand.
  final bool publicByDefault;

  @override
  State<CreateTableScreen> createState() => _CreateTableScreenState();
}

class _CreateTableScreenState extends State<CreateTableScreen> {
  final _title = TextEditingController();
  final _rules = TextEditingController();
  double _suggestMin = 5, _voteMin = 10, _players = 3;
  late bool _public = widget.publicByDefault;
  bool _busy = false;

  Future<void> _create() async {
    if (_title.text.trim().length < 3) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Ask a question of at least a few words.')));
      return;
    }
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
        Row(children: [
          Text(label.toUpperCase(), style: ArenaText.label(size: 11, color: ArenaColors.marble.withValues(alpha: 0.7))),
          const Spacer(),
          Text('${v.round()} $unit', style: ArenaText.heading(size: 15, color: ArenaColors.gold)),
        ]),
        Slider(value: v, min: min, max: max, divisions: (max - min).round(), onChanged: f),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('OPEN A TABLE')),
      body: ArenaBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                children: [
                  Text('THE QUESTION', style: ArenaText.label()),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _title,
                    maxLength: 200,
                    maxLines: 3,
                    minLines: 2,
                    style: ArenaText.heading(size: 18),
                    decoration: InputDecoration(
                      hintText: 'What is a good life?',
                      suffixIcon: IconButton(
                        tooltip: 'Surprise me',
                        icon: const Icon(Icons.casino_outlined, color: ArenaColors.gold),
                        onPressed: () async {
                          final q = await Api.randomQuestion();
                          if (q != null && mounted) setState(() => _title.text = q);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _rules,
                    maxLines: 3,
                    style: ArenaText.body(color: ArenaColors.marble),
                    decoration: const InputDecoration(labelText: 'Rules (optional)'),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                    decoration: stoneDecoration(),
                    child: Column(children: [
                      _slider('Time to propose', _suggestMin, 1, 60, 'min', (v) => setState(() => _suggestMin = v)),
                      _slider('Time to vote', _voteMin, 1, 60, 'min', (v) => setState(() => _voteMin = v)),
                      _slider('Players to start', _players, 2, 20, '', (v) => setState(() => _players = v)),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('PUBLIC', style: ArenaText.label(size: 11, color: ArenaColors.marble)),
                        subtitle: Text('Players who press PLAY can be matched into it',
                            style: ArenaText.body(size: 12, color: ArenaColors.marble.withValues(alpha: 0.6))),
                        value: _public,
                        onChanged: (v) => setState(() => _public = v),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 28),
                  Center(
                    child: GoldButton(label: 'OPEN THE TABLE', icon: Icons.account_balance, busy: _busy, onPressed: _create),
                  ),
                ].animate(interval: 50.ms).fadeIn(duration: 300.ms).slideY(begin: 0.05),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
