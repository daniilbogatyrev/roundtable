import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../util.dart';
import '../widgets/phase_timer.dart';
import '../widgets/report_dialog.dart';
import 'chain_screen.dart';

typedef Json = Map<String, dynamic>;

class TableScreen extends StatefulWidget {
  const TableScreen({super.key, required this.branchId});
  final String branchId;

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  late final Future<Json> _info = sb
      .from('branches')
      .select('*, tables(*)')
      .eq('id', widget.branchId)
      .single()
      .then((r) => Json.from(r));
  late final Stream<Json?> _branch = sb
      .from('branches')
      .stream(primaryKey: ['id'])
      .eq('id', widget.branchId)
      .map((rows) => rows.isEmpty ? null : rows.first);
  late final Stream<List<Json>> _blocks =
      sb.from('blocks').stream(primaryKey: ['id']).eq('branch_id', widget.branchId);
  late final Stream<List<Json>> _members = sb
      .from('branch_members')
      .stream(primaryKey: ['branch_id', 'user_id'])
      .eq('branch_id', widget.branchId);

  void _error(Object e) {
    if (!mounted) return;
    final msg = e is Exception ? e.toString().replaceFirst('PostgrestException', '') : '$e';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _advance() async {
    try {
      await Api.advance(widget.branchId);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Json>(
      future: _info,
      builder: (context, infoSnap) {
        if (infoSnap.hasError) return Scaffold(appBar: AppBar(), body: Center(child: Text('${infoSnap.error}')));
        if (!infoSnap.hasData) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
        final table = infoSnap.data!['tables'] as Json;
        return StreamBuilder<List<Json>>(
          stream: _members,
          builder: (context, memSnap) {
            final members = memSnap.data;
            final iAmIn = members == null || members.any((m) => m['user_id'] == myId);
            return Scaffold(
              appBar: AppBar(
                title: Text(table['title'] as String, overflow: TextOverflow.ellipsis),
                actions: [
                  IconButton(
                    tooltip: 'Chain',
                    icon: const Icon(Icons.account_tree_outlined),
                    onPressed: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => ChainScreen(branchId: widget.branchId))),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'code') {
                        await Clipboard.setData(ClipboardData(text: table['join_code'] as String));
                      } else if (v == 'leave') {
                        await Api.leaveBranch(widget.branchId);
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'code', child: Text('Copy code ${table['join_code']}')),
                      const PopupMenuItem(value: 'leave', child: Text('Leave table')),
                    ],
                  ),
                ],
              ),
              body: !iAmIn
                  ? _Notice(
                      icon: Icons.call_split,
                      text: 'You are no longer part of this branch. If you followed a fork, find it under "My tables".',
                      action: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')))
                  : StreamBuilder<Json?>(
                      stream: _branch,
                      builder: (context, bSnap) {
                        final b = bSnap.data;
                        if (b == null) return const Center(child: CircularProgressIndicator());
                        return _phaseView(b, table, members?.length ?? 0);
                      },
                    ),
            );
          },
        );
      },
    );
  }

  Widget _phaseView(Json b, Json table, int memberCount) {
    final endsAt = b['phase_ends_at'] == null ? null : DateTime.parse(b['phase_ends_at'] as String).toLocal();
    final timer = PhaseTimer(key: ValueKey('${b['phase']}-${b['round']}'), endsAt: endsAt, onExpired: _advance);
    switch (b['phase'] as String) {
      case 'lobby':
        return _Lobby(
          table: table,
          members: memberCount,
          isHost: table['host_id'] == myId,
          onStart: () => Api.startTable(widget.branchId).catchError(_error),
        );
      case 'suggesting':
        return _Suggesting(branch: b, blocks: _blocks, timer: timer, onError: _error);
      case 'voting':
        return _Voting(branch: b, blocks: _blocks, timer: timer, onError: _error);
      case 'forking':
        return _Forking(branch: b, blocks: _blocks, timer: timer, onError: _error);
      default:
        return _Notice(
          icon: Icons.flag_outlined,
          text: 'This table has ended. The chain below is the result.',
          action: FilledButton(
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => ChainScreen(branchId: widget.branchId))),
            child: const Text('Read the chain'),
          ),
        );
    }
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ]),
        ),
      );
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.table, required this.members, required this.isHost, required this.onStart});
  final Json table;
  final int members;
  final bool isHost;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final need = table['min_players'] as int;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Share this code', style: t.bodyLarge),
          const SizedBox(height: 8),
          SelectableText(table['join_code'] as String,
              style: t.displayMedium?.copyWith(letterSpacing: 6, fontWeight: FontWeight.bold)),
          const SizedBox(height: 24),
          Text('$members / $need players'),
          const SizedBox(height: 4),
          const Text('The table starts automatically when enough people have joined.',
              textAlign: TextAlign.center),
          if ((table['rules'] as String).isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Rules', style: t.titleSmall),
            Text(table['rules'] as String, textAlign: TextAlign.center),
          ],
          if (isHost) ...[
            const SizedBox(height: 24),
            FilledButton(onPressed: members >= 2 ? onStart : null, child: const Text('Start now')),
          ],
        ]),
      ),
    );
  }
}

/// Zeigt oberhalb jeder Phase die bisherige Position (letzter Block der Kette).
class _Position extends StatelessWidget {
  const _Position({required this.branch});
  final Json branch;

  @override
  Widget build(BuildContext context) {
    if (branch['head_block_id'] == null) return const SizedBox.shrink();
    return FutureBuilder(
      key: ValueKey(branch['head_block_id']),
      future: Api.chain(branch['id'] as String),
      builder: (context, snap) {
        final chain = snap.data;
        if (chain == null || chain.isEmpty) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Where we are · block ${chain.length}', style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 4),
              Text(chain.first['body'] as String, maxLines: 4, overflow: TextOverflow.ellipsis),
            ]),
          ),
        );
      },
    );
  }
}

class _PhaseHeader extends StatelessWidget {
  const _PhaseHeader({required this.title, required this.subtitle, required this.timer});
  final String title, subtitle;
  final Widget timer;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          timer,
        ]),
      );
}

class _Suggesting extends StatefulWidget {
  const _Suggesting({required this.branch, required this.blocks, required this.timer, required this.onError});
  final Json branch;
  final Stream<List<Json>> blocks;
  final Widget timer;
  final void Function(Object) onError;

  @override
  State<_Suggesting> createState() => _SuggestingState();
}

class _SuggestingState extends State<_Suggesting> {
  final _c = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (_c.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await Api.submitBlock(widget.branch['id'] as String, _c.text);
    } catch (e) {
      widget.onError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _PhaseHeader(
          title: 'Suggest', subtitle: 'Round ${widget.branch['round']} · one proposal each', timer: widget.timer),
      _Position(branch: widget.branch),
      Expanded(
        child: StreamBuilder<List<Json>>(
          stream: widget.blocks,
          builder: (context, snap) {
            final mine = (snap.data ?? [])
                .where((b) => b['author_id'] == myId && b['round'] == widget.branch['round'] && b['is_none'] != true);
            if (mine.isNotEmpty) {
              return _Notice(
                  icon: Icons.check_circle_outline,
                  text: 'Your proposal is in:\n\n“${mine.first['body']}”\n\nWaiting for the others…');
            }
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Expanded(
                  child: TextField(
                    controller: _c,
                    maxLines: null,
                    expands: true,
                    maxLength: 2000,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: const InputDecoration(
                        hintText: 'If you have nothing to add, you can also stay silent.',
                        border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: _busy ? null : _submit, child: const Text('Submit proposal')),
                ),
              ]),
            );
          },
        ),
      ),
    ]);
  }
}

/// Abstimmung als Karten-Pager statt Feed: ein Vorschlag im Fokus, Wischen zum nächsten.
class _Voting extends StatefulWidget {
  const _Voting({required this.branch, required this.blocks, required this.timer, required this.onError});
  final Json branch;
  final Stream<List<Json>> blocks;
  final Widget timer;
  final void Function(Object) onError;

  @override
  State<_Voting> createState() => _VotingState();
}

class _VotingState extends State<_Voting> {
  String? _myVote;
  final _page = PageController(viewportFraction: 0.9);
  int _index = 0;

  @override
  void initState() {
    super.initState();
    Api.myVote(widget.branch['id'] as String, widget.branch['round'] as int).then((v) {
      if (mounted) setState(() => _myVote = v['block_id']);
    });
  }

  Future<void> _vote(String blockId) async {
    try {
      await Api.castVote(widget.branch['id'] as String, blockId);
      if (mounted) setState(() => _myVote = blockId);
    } catch (e) {
      widget.onError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _PhaseHeader(title: 'Vote', subtitle: 'Read every proposal, then choose one', timer: widget.timer),
      Expanded(
        child: StreamBuilder<List<Json>>(
          stream: widget.blocks,
          builder: (context, snap) {
            final round = widget.branch['round'];
            final raw = (snap.data ?? []).where((b) => b['round'] == round && b['status'] == 'proposed').toList();
            if (raw.isEmpty) return const Center(child: CircularProgressIndicator());
            final cards = seededShuffle(raw, '$myId-${widget.branch['id']}-$round');
            return Column(children: [
              Expanded(
                child: PageView.builder(
                  controller: _page,
                  scrollDirection: Axis.vertical,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemCount: cards.length,
                  itemBuilder: (_, i) {
                    final b = cards[i];
                    final isMine = b['author_id'] == myId;
                    final selected = _myVote == b['id'];
                    final none = b['is_none'] == true;
                    final cs = Theme.of(context).colorScheme;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      child: Card(
                        elevation: selected ? 6 : 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(color: selected ? cs.primary : Colors.transparent, width: 2),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Expanded(
                              child: SingleChildScrollView(
                                child: Text(none ? 'None of these — let’s discuss this again.' : b['body'] as String,
                                    style: TextStyle(
                                        fontSize: 20, height: 1.45, fontStyle: none ? FontStyle.italic : null)),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(children: [
                              if (!none && !isMine)
                                IconButton(
                                    tooltip: 'Report',
                                    icon: const Icon(Icons.flag_outlined),
                                    onPressed: () => reportBlockDialog(context, b['id'] as String)),
                              const Spacer(),
                              if (isMine)
                                const Text('Your proposal')
                              else
                                FilledButton.icon(
                                  onPressed: () => _vote(b['id'] as String),
                                  icon: Icon(selected ? Icons.check : Icons.how_to_vote_outlined),
                                  label: Text(selected ? 'Your vote' : 'Vote'),
                                ),
                            ]),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('${_index + 1} / ${cards.length}', style: Theme.of(context).textTheme.bodySmall),
              ),
            ]);
          },
        ),
      ),
    ]);
  }
}

class _Forking extends StatefulWidget {
  const _Forking({required this.branch, required this.blocks, required this.timer, required this.onError});
  final Json branch;
  final Stream<List<Json>> blocks;
  final Widget timer;
  final void Function(Object) onError;

  @override
  State<_Forking> createState() => _ForkingState();
}

class _ForkingState extends State<_Forking> {
  String? _choice;
  String? _myVote;

  @override
  void initState() {
    super.initState();
    final id = widget.branch['id'] as String, round = widget.branch['round'] as int;
    Api.myVote(id, round).then((v) => mounted ? setState(() => _myVote = v['block_id']) : null);
    Api.myForkChoice(id, round).then((v) => mounted ? setState(() => _choice = v) : null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _PhaseHeader(
          title: 'Result', subtitle: 'Two or more people can branch off with a losing idea', timer: widget.timer),
      Expanded(
        child: StreamBuilder<List<Json>>(
          stream: widget.blocks,
          builder: (context, snap) {
            final round = widget.branch['round'];
            final all = (snap.data ?? []).where((b) => b['round'] == round && b['is_none'] != true).toList()
              ..sort((a, b) => (b['votes_count'] as int).compareTo(a['votes_count'] as int));
            return ListView(padding: const EdgeInsets.all(16), children: [
              for (final b in all)
                Card(
                  color: b['status'] == 'winner' ? Theme.of(context).colorScheme.primaryContainer : null,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(b['status'] == 'winner' ? 'Winner · ${b['votes_count']} votes' : '${b['votes_count']} votes',
                          style: Theme.of(context).textTheme.labelMedium),
                      const SizedBox(height: 4),
                      Text(b['body'] as String, style: const TextStyle(fontSize: 16)),
                      if (b['status'] == 'proposed' && _myVote == b['id'])
                        Align(
                          alignment: Alignment.centerRight,
                          child: _choice == b['id']
                              ? const Chip(label: Text('You follow this fork'))
                              : OutlinedButton.icon(
                                  icon: const Icon(Icons.call_split),
                                  label: const Text('Follow this idea in a fork'),
                                  onPressed: () async {
                                    try {
                                      await Api.joinFork(widget.branch['id'] as String, b['id'] as String);
                                      setState(() => _choice = b['id'] as String);
                                    } catch (e) {
                                      widget.onError(e);
                                    }
                                  }),
                        ),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      ),
    ]);
  }
}
