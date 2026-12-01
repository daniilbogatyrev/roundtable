import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../tree/tree_screen.dart';
import '../util.dart';
import '../widgets/arena_widgets.dart';
import '../widgets/phase_timer.dart';
import 'phases/common.dart';
import 'phases/fork_view.dart';
import 'phases/queue_view.dart';
import 'phases/reveal.dart';
import 'phases/suggest_view.dart';
import 'phases/vote_view.dart';

/// Ein Table aus Sicht eines Branches. Wechselt mit der Phase zwischen Warteschlange,
/// Vorschlagen, Abstimmen und Ergebnis und spielt beim Wechsel Enthüllung bzw. Banner ab.
class TableScreen extends StatefulWidget {
  const TableScreen({super.key, required this.branchId, this.intro = false});
  final String branchId;

  /// Beim Betreten einer laufenden Partie die Frage einmal groß enthüllen.
  final bool intro;

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  /// Branches, deren Frage in dieser App-Sitzung schon enthüllt wurde.
  static final _revealed = <String>{};

  Json? _table;
  Json? _branch;
  List<Json>? _blocks;
  List<Json>? _members;
  final Map<String, String> _names = {};
  Object? _error;
  Widget? _overlay;
  final _subs = <StreamSubscription<dynamic>>[];

  @override
  void initState() {
    super.initState();
    sb.from('branches').select('tables(*)').eq('id', widget.branchId).single().then((r) {
      if (mounted) setState(() => _table = Json.from(r['tables'] as Map));
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    });
    _subs.addAll([
      sb
          .from('branches')
          .stream(primaryKey: ['id'])
          .eq('id', widget.branchId)
          .listen((rows) => _onBranch(rows.isEmpty ? null : rows.first), onError: _onStreamError),
      sb
          .from('branch_members')
          .stream(primaryKey: ['branch_id', 'user_id'])
          .eq('branch_id', widget.branchId)
          .listen(_onMembers, onError: _onStreamError),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// Blöcke neu laden. Kein Realtime-Stream: Vorschläge werden erst mit Beginn der Abstimmung
  /// sichtbar, ohne dass sich die Zeilen ändern, und Realtime würde sie deshalb nie nachliefern.
  /// Jede relevante Änderung (Phasenwechsel, Rundenergebnis) zeigt sich aber am Branch.
  Future<void> _loadBlocks() async {
    try {
      final rows = await sb.from('blocks').select().eq('branch_id', widget.branchId);
      if (mounted) setState(() => _blocks = Api.maskBlocked(List<Json>.from(rows)));
    } catch (e) {
      _onStreamError(e);
    }
  }

  void _onStreamError(Object e) {
    if (mounted) setState(() => _error = e);
  }

  void _onMembers(List<Json> rows) {
    setState(() => _members = rows);
    final missing = rows.map((m) => m['user_id'] as String).where((id) => !_names.containsKey(id));
    if (missing.isNotEmpty) {
      Api.names(missing).then((n) {
        if (mounted) setState(() => _names.addAll(n));
      });
    }
  }

  void _onBranch(Json? b) {
    if (b == null) return;
    final prev = _branch;
    Widget? overlay;
    final phase = b['phase'] as String;
    final round = b['round'] as int;
    final live = phase == 'suggesting' || phase == 'voting' || phase == 'forking';

    if (prev == null) {
      if (widget.intro && live && !_revealed.contains(widget.branchId)) overlay = _reveal(phase, round);
    } else if (prev['phase'] == 'lobby' && phase != 'lobby' && live) {
      overlay = _reveal(phase, round);
    } else if (prev['phase'] != phase || prev['round'] != round) {
      final banner = PhaseBanner.forPhase(phase, round);
      if (banner != null) {
        overlay = PhaseBanner(
          key: UniqueKey(),
          title: banner.title,
          subtitle: banner.subtitle,
          onDone: _clearOverlay,
        );
      }
    }
    setState(() {
      _branch = b;
      if (overlay != null) _overlay = overlay;
    });
    _loadBlocks();
  }

  Widget? _reveal(String phase, int round) {
    final title = _table?['title'] as String?;
    if (title == null) {
      // Tabellendaten noch nicht da: kurz warten und dann enthüllen.
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted && _table != null && !_revealed.contains(widget.branchId)) {
          setState(() => _overlay = _reveal(phase, round));
        }
      });
      return null;
    }
    _revealed.add(widget.branchId);
    return QuestionReveal(key: UniqueKey(), question: title, round: round, phase: phase, onDone: _clearOverlay);
  }

  void _clearOverlay() {
    if (mounted) setState(() => _overlay = null);
  }

  void _showError(Object e) {
    if (!mounted) return;
    final msg = '$e'.replaceFirst('PostgrestException', '');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _advance() async {
    try {
      await Api.advance(widget.branchId);
    } catch (_) {}
  }

  void _openTree() {
    final table = _table;
    if (table == null) return;
    Navigator.push(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, __, ___) => TreeScreen(
          tableId: table['id'] as String,
          branchId: widget.branchId,
          title: table['title'] as String,
          rules: (table['rules'] as String?) ?? '',
        ),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final table = _table;
    final b = _branch;
    final phase = b?['phase'] as String?;
    final inLobby = phase == 'lobby';
    final look = phaseLook(phase);

    return Stack(children: [
      Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              b == null
                  ? 'ROUNDTABLE'
                  : inLobby
                      ? 'MATCHMAKING'
                      : '${look.label} · ROUND ${romanNumeral(b['round'] as int)}',
              style: ArenaText.label(size: 11, color: look.color),
            ),
            // Die Frage bleibt bis zum Start verborgen; sie wird groß enthüllt.
            if (table != null && !inLobby)
              Text(table['title'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: ArenaText.heading(size: 16)),
          ]),
          actions: [
            if (!inLobby)
              IconButton(tooltip: 'Tree', icon: const Icon(Icons.account_tree_outlined), onPressed: _openTree),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'code' && table != null) {
                  await Clipboard.setData(ClipboardData(text: table['join_code'] as String));
                } else if (v == 'leave') {
                  await Api.leaveBranch(widget.branchId);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              itemBuilder: (_) => [
                if (table != null) PopupMenuItem(value: 'code', child: Text('Copy code ${table['join_code']}')),
                const PopupMenuItem(value: 'leave', child: Text('Leave table')),
              ],
            ),
          ],
        ),
        body: ArenaBackground(child: SafeArea(child: _body())),
      ),
      if (_overlay != null) Positioned.fill(child: _overlay!),
    ]);
  }

  Widget _body() {
    if (_error != null && (_table == null || _branch == null)) {
      return ArenaNotice(icon: Icons.error_outline, title: 'Something went wrong', text: '$_error');
    }
    final table = _table, b = _branch, members = _members;
    if (table == null || b == null) return const Center(child: CircularProgressIndicator());

    final iAmIn = members == null || members.any((m) => m['user_id'] == myId);
    if (!iAmIn) {
      return ArenaNotice(
        icon: Icons.call_split,
        title: 'You followed a fork',
        text: 'You are no longer part of this branch. Your new branch is under "Your tables".',
        action: ArenaPill(label: 'BACK TO THE AGORA', icon: Icons.west, onPressed: () => Navigator.pop(context)),
      );
    }

    final phase = b['phase'] as String;
    final endsAt = b['phase_ends_at'] == null ? null : DateTime.parse(b['phase_ends_at'] as String).toLocal();
    final startedAt = b['phase_started_at'] == null ? null : DateTime.parse(b['phase_started_at'] as String).toLocal();
    final timer = PhaseTimer(
      key: ValueKey('$phase-${b['round']}'),
      endsAt: endsAt,
      startedAt: startedAt,
      onExpired: _advance,
    );

    final Widget view = switch (phase) {
      'lobby' => QueueView(
          table: table,
          members: members ?? const [],
          names: _names,
          isHost: table['host_id'] == myId,
          onStart: () => Api.startTable(widget.branchId).catchError(_showError),
        ),
      'suggesting' => SuggestView(branch: b, blocks: _blocks, timer: timer, onError: _showError, onSubmitted: _loadBlocks),
      'voting' => VoteView(branch: b, blocks: _blocks, timer: timer, onError: _showError),
      'forking' => ForkView(branch: b, blocks: _blocks, timer: timer, onError: _showError),
      _ => ArenaNotice(
          icon: Icons.account_balance,
          title: 'The table rests',
          text: 'Nobody proposed anything more. The tree shows how the discussion unfolded.',
          action: GoldButton(label: 'EXPLORE THE TREE', icon: Icons.account_tree_outlined, onPressed: _openTree),
        ),
    };

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey('$phase-${b['round']}'),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: view)),
      ),
    );
  }
}
