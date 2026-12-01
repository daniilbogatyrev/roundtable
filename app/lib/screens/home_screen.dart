import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../widgets/arena_widgets.dart';
import 'create_table_screen.dart';
import 'matchmaking_screen.dart';
import 'profile_screen.dart';
import 'table_screen.dart';

typedef _Json = Map<String, dynamic>;

/// Die Agora: Startbildschirm im Stil einer Spiel-Lobby mit großem PLAY-Knopf.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<({List<_Json> mine, List<_Json> arenas, String? name})> _data = _load();

  Future<({List<_Json> mine, List<_Json> arenas, String? name})> _load() async {
    final r = await Future.wait([Api.myBranches(), Api.openArenas(), Api.myName()]);
    return (
      mine: (r[0] as List).cast<_Json>(),
      arenas: (r[1] as List).cast<_Json>(),
      name: r[2] as String?,
    );
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _data = f);
    await f;
  }

  /// [intro]: beim Hineinfallen über PLAY, Code oder neuen Table die Frage groß enthüllen.
  Future<void> _open(String branchId, {bool intro = true}) async {
    await Navigator.push(context, _fadeRoute(TableScreen(branchId: branchId, intro: intro)));
    if (mounted) _refresh();
  }

  void _snack(Object e) {
    if (!mounted) return;
    final msg = '$e'.replaceFirst('PostgrestException', '').replaceFirst('Exception: ', '');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _join([String? presetCode]) async {
    final code = presetCode ?? await _askCode();
    if (code == null || code.trim().isEmpty) return;
    try {
      await _open(await Api.joinTable(code));
    } catch (e) {
      _snack(e);
    }
  }

  Future<void> _create({bool public = false}) async {
    final id = await Navigator.push<String>(
        context, _fadeRoute(CreateTableScreen(publicByDefault: public)));
    if (id != null) await _open(id);
  }

  /// PLAY: ab in die Server-Warteschlange; das Matchmaking bildet den Table.
  Future<void> _quickPlay() async {
    await Navigator.push(context, _fadeRoute(const MatchmakingScreen()));
    if (mounted) _refresh();
  }

  Future<void> _openProfile() async {
    await Navigator.push(context, _fadeRoute(const ProfileScreen()));
    if (mounted) _refresh();
  }

  Future<String?> _askCode() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enter a code'),
        content: TextField(
          controller: c,
          autofocus: true,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          style: ArenaText.heading(size: 26).copyWith(letterSpacing: 8),
          decoration: const InputDecoration(hintText: 'ABC123'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('JOIN')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ArenaBackground(
        child: SafeArea(
          child: FutureBuilder(
            future: _data,
            builder: (context, snap) {
              final data = snap.data;
              return RefreshIndicator(
                onRefresh: _refresh,
                child: CustomScrollView(slivers: [
                  SliverToBoxAdapter(child: _header(data?.name)),
                  SliverToBoxAdapter(child: _hero()),
                  if (snap.hasError)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('${snap.error}', textAlign: TextAlign.center),
                      ),
                    )
                  else if (data == null)
                    const SliverToBoxAdapter(
                      child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
                    )
                  else ...[
                    SliverToBoxAdapter(child: _myTables(data.mine)),
                    SliverToBoxAdapter(child: SectionTitle('OPEN TABLES', trailing: _refreshButton())),
                    if (data.arenas.where(_isJoinable).isEmpty)
                      SliverToBoxAdapter(child: _empty('No open tables. Be the first to open one.'))
                    else
                      SliverList.list(children: [
                        for (final (i, a) in data.arenas.where(_isJoinable).indexed)
                          _ArenaRow(arena: a, onTap: () => _join(a['join_code'] as String))
                              .animate(delay: (60 * i).ms)
                              .fadeIn(duration: 300.ms)
                              .slideX(begin: 0.05),
                      ]),
                    const SliverToBoxAdapter(child: SizedBox(height: 48)),
                  ],
                ]),
              );
            },
          ),
        ),
      ),
    );
  }

  static bool _isJoinable(_Json a) {
    final phase = (a['main'] as _Json?)?['phase'];
    return phase != null && phase != 'closed';
  }

  Widget _refreshButton() => IconButton(
        tooltip: 'Refresh',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.refresh, size: 18, color: ArenaColors.gold),
        onPressed: _refresh,
      );

  Widget _header(String? name) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: Row(children: [
          const Icon(Icons.account_balance, color: ArenaColors.gold, size: 26),
          const SizedBox(width: 10),
          Text('ROUNDTABLE', style: ArenaText.heading(size: 20, color: ArenaColors.gold, weight: FontWeight.w900)),
          const Spacer(),
          if (name != null)
            InkWell(
              onTap: _openProfile,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(children: [
                  Text(name, style: ArenaText.body(size: 14, color: ArenaColors.marble, weight: FontWeight.w600)),
                  const SizedBox(width: 10),
                  PlayerToken(name: name, size: 38, me: true),
                ]),
              ),
            ),
        ]),
      ).animate().fadeIn(duration: 400.ms);

  Widget _hero() => Padding(
        padding: const EdgeInsets.fromLTRB(24, 40, 24, 8),
        child: Column(children: [
          Text('THE AGORA AWAITS', style: ArenaText.label(size: 12)),
          const SizedBox(height: 12),
          Text('Many voices.\nOne line of thought.',
              textAlign: TextAlign.center, style: ArenaText.heading(size: 30, weight: FontWeight.w800)),
          const SizedBox(height: 36),
          GoldButton(
            label: 'PLAY',
            icon: Icons.play_arrow_rounded,
            big: true,
            pulse: true,
            onPressed: _quickPlay,
          ),
          const SizedBox(height: 12),
          Text('Get matched with 3 to 6 philosophers',
              style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.6))),
          const SizedBox(height: 24),
          Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
            ArenaPill(label: 'JOIN WITH CODE', icon: Icons.vpn_key_outlined, onPressed: () => _join()),
            ArenaPill(label: 'OPEN A TABLE', icon: Icons.add, onPressed: () => _create()),
          ]),
        ]),
      ).animate().fadeIn(duration: 500.ms, delay: 100.ms).slideY(begin: 0.05);

  Widget _myTables(List<_Json> mine) {
    if (mine.isEmpty) {
      return Column(children: [
        const SectionTitle('YOUR TABLES'),
        _empty('You have not joined a table yet. Press PLAY.'),
      ]);
    }
    const order = {'voting': 0, 'suggesting': 0, 'forking': 0, 'lobby': 1, 'closed': 2};
    final branches = mine.map((m) => m['branches'] as _Json).toList()
      ..sort((a, b) => (order[a['phase']] ?? 3).compareTo(order[b['phase']] ?? 3));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('YOUR TABLES'),
      SizedBox(
        height: 168,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          scrollDirection: Axis.horizontal,
          itemCount: branches.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) => _TableCard(branch: branches[i], onTap: () => _open(branches[i]['id'] as String, intro: false))
              .animate(delay: (70 * i).ms)
              .fadeIn(duration: 350.ms)
              .slideX(begin: 0.15, curve: Curves.easeOutCubic),
        ),
      ),
    ]);
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Text(text,
            textAlign: TextAlign.center,
            style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.5))),
      );
}

Route<T> _fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, anim, __, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: Tween(begin: 1.03, end: 1.0).animate(anim), child: child),
      ),
    );

class _LiveDot extends StatelessWidget {
  const _LiveDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color, boxShadow: [
          BoxShadow(color: color, blurRadius: 6),
        ]),
      ).animate(onPlay: (c) => c.repeat(reverse: true)).fade(begin: 1, end: 0.3, duration: 800.ms);
}

/// Karte eines eigenen Tables im horizontalen Karussell.
class _TableCard extends StatelessWidget {
  const _TableCard({required this.branch, required this.onTap});
  final _Json branch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final table = branch['tables'] as _Json;
    final look = phaseLook(branch['phase'] as String?);
    final fork = branch['origin_block_id'] != null;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 230,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [look.color.withValues(alpha: 0.18), ArenaColors.nightHigh.withValues(alpha: 0.9)],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: look.color.withValues(alpha: look.live ? 0.8 : 0.3), width: 1.6),
            boxShadow: look.live ? [BoxShadow(color: look.color.withValues(alpha: 0.2), blurRadius: 16)] : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (look.live) ...[_LiveDot(color: look.color), const SizedBox(width: 8)],
              Text(look.label, style: ArenaText.label(size: 10, color: look.color)),
              const Spacer(),
              if (fork) const Ribbon(text: 'FORK', color: ArenaColors.terracotta),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: Text(table['title'] as String,
                  maxLines: 3, overflow: TextOverflow.ellipsis, style: ArenaText.heading(size: 15)),
            ),
            Row(children: [
              if (branch['phase'] != 'lobby') RoundBadge(round: branch['round'] as int, size: 10),
              const Spacer(),
              Text(table['join_code'] as String,
                  style: ArenaText.label(size: 10, color: ArenaColors.marble.withValues(alpha: 0.4))),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Zeile eines offenen, öffentlichen Tables.
class _ArenaRow extends StatelessWidget {
  const _ArenaRow({required this.arena, required this.onTap});
  final _Json arena;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final main = arena['main'] as _Json?;
    final look = phaseLook(main?['phase'] as String?);
    final lobby = main?['phase'] == 'lobby';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            decoration: stoneDecoration(),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    _LiveDot(color: look.color),
                    const SizedBox(width: 8),
                    Text(
                      lobby ? 'GATHERING · STARTS AT ${arena['min_players']}' : '${look.label} · ROUND ${main?['round']}',
                      style: ArenaText.label(size: 10, color: look.color),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(arena['title'] as String,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: ArenaText.heading(size: 15)),
                ]),
              ),
              const SizedBox(width: 12),
              Text('ENTER', style: ArenaText.label(size: 11)),
              const Icon(Icons.chevron_right, color: ArenaColors.gold),
            ]),
          ),
        ),
      ),
    );
  }
}
