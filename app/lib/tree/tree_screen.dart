import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../util.dart';
import '../widgets/arena_widgets.dart';
import '../widgets/report_dialog.dart';
import 'tree_edges_painter.dart';
import 'tree_layout.dart';
import 'tree_model.dart';
import 'tree_nodes.dart';

/// Der ganze Gesprächsbaum eines Tables, von links (die Frage) nach rechts (die Gegenwart).
class TreeScreen extends StatefulWidget {
  const TreeScreen({super.key, required this.tableId, required this.branchId, required this.title, this.rules = ''});

  final String tableId;

  /// Der Branch, aus dem der Nutzer kommt; dort steht "You are here".
  final String branchId;
  final String title;
  final String rules;

  @override
  State<TreeScreen> createState() => _TreeScreenState();
}

// Zeitplan des Intros: Knoten erscheinen Spalte für Spalte.
const _introLeadMs = 250;
const _introStepMs = 120;
const _nodeFadeMs = 420;

class _TreeScreenState extends State<TreeScreen> with TickerProviderStateMixin {
  final _tc = TransformationController();
  late final _camera = AnimationController(vsync: this);
  late final _reveal = AnimationController(vsync: this);
  late final _relayout = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _flow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  Animation<Matrix4>? _cameraTween;

  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  Timer? _debounce;
  List<TreeBranch>? _branches;
  List<TreeBlock>? _blocks;
  Object? _error;

  DiscussionTree? _tree;
  TreeLayout? _layout;
  Map<String, Rect> _fromRects = const {};
  final Set<String> _expanded = {};
  bool _expandAll = false;
  bool _introPlayed = false;
  int _introTotalMs = 0;
  Size _viewport = Size.zero;

  @override
  void initState() {
    super.initState();
    _camera.addListener(() {
      final t = _cameraTween;
      if (t != null) _tc.value = t.value;
    });
    _sub = sb
        .from('branches')
        .stream(primaryKey: ['id'])
        .eq('table_id', widget.tableId)
        .listen(_onBranches, onError: (Object e) => setState(() => _error = e));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    _camera.dispose();
    _reveal.dispose();
    _relayout.dispose();
    _flow.dispose();
    _tc.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ Daten

  void _onBranches(List<Map<String, dynamic>> rows) {
    _branches = rows.map(TreeBranch.fromJson).toList();
    _debounce?.cancel();
    _debounce = Timer(_blocks == null ? Duration.zero : const Duration(milliseconds: 500), _fetch);
  }

  Future<void> _fetch() async {
    try {
      final rows = await Api.tableTree(widget.tableId);
      if (!mounted) return;
      _blocks = rows.map(TreeBlock.fromJson).toList();
      _error = null;
      _rebuild();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _rebuild() {
    final branches = _branches, blocks = _blocks;
    if (branches == null || blocks == null) return;
    final tree = buildTree(
      title: widget.title,
      rules: widget.rules,
      blocks: blocks,
      branches: branches,
      myBranchId: widget.branchId,
      expandedDecks: _expanded,
      expandAll: _expandAll,
    );
    final layout = layoutTree(tree);
    final first = _layout == null;
    setState(() {
      if (!first) {
        // Aktuelle (ggf. noch animierte) Positionen als Startpunkt der Umordnung merken.
        _fromRects = {for (final n in _tree!.nodes) n.id: _rectOf(n)};
      }
      _tree = tree;
      _layout = layout;
    });
    if (first) {
      _introTotalMs = _introLeadMs + tree.maxDepth * _introStepMs + _nodeFadeMs;
      WidgetsBinding.instance.addPostFrameCallback((_) => _playIntro());
    } else {
      _relayout.forward(from: 0);
    }
  }

  // ------------------------------------------------------------------ Geometrie & Kamera

  Rect _rectOf(TreeNode n) {
    final to = _layout!.rects[n.id]!;
    final from = _fromRects[n.id];
    if (from == null || _relayout.isCompleted || !_relayout.isAnimating) return to;
    return Rect.lerp(from, to, Curves.easeOutCubic.transform(_relayout.value))!;
  }

  double get _scale => (_viewport.width / 1000).clamp(0.62, 1.0);

  Matrix4 _matrixCentering(Rect r, {double? anchorX}) {
    final s = _scale;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final cx = anchorX ?? _viewport.width / 2;
    final cy = topInset + (_viewport.height - topInset) / 2 - 24;
    return Matrix4.diagonal3Values(s, s, 1)..setTranslationRaw(cx - r.center.dx * s, cy - r.center.dy * s, 0);
  }

  Matrix4 _questionView() {
    final r = _layout!.rectOf(_tree!.root);
    return _matrixCentering(r, anchorX: math.max(_viewport.width * 0.28, r.width * _scale / 2 + 24));
  }

  void _flyTo(Matrix4 target, {Duration? duration}) {
    final from = _tc.value;
    final dist = (from.getTranslation() - target.getTranslation()).length;
    _cameraTween = Matrix4Tween(begin: from, end: target)
        .animate(CurvedAnimation(parent: _camera, curve: Curves.easeInOutCubic));
    _camera.duration = duration ?? Duration(milliseconds: (dist * 1.1).clamp(500, 2600).round());
    _camera.forward(from: 0);
  }

  void _flyToNode(TreeNode n) => _flyTo(_matrixCentering(_layout!.rectOf(n)));

  void _playIntro() {
    if (!mounted || _layout == null) return;
    _tc.value = _questionView();
    _reveal.duration = Duration(milliseconds: _introTotalMs);
    _reveal.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _introPlayed = true);
    });
    final focus = _tree!.focus;
    if (focus != _tree!.root) {
      Future.delayed(const Duration(milliseconds: 650), () {
        if (mounted && !_camera.isAnimating) _flyToNode(focus);
      });
    }
  }

  /// Zeichenfortschritt einer Kante zur Tiefe [depth] während des Intros.
  double _edgeReveal(int depth) {
    if (_introPlayed) return 1;
    final elapsed = _reveal.value * _introTotalMs;
    final start = _introLeadMs + (depth - 1) * _introStepMs + 60;
    return ((elapsed - start) / 280).clamp(0.0, 1.0);
  }

  // ------------------------------------------------------------------ Interaktion

  void _toggleAll() {
    _expandAll = !_expandAll;
    if (!_expandAll) _expanded.clear();
    _rebuild();
  }

  void _expandDeck(TreeNode deck) {
    _expanded.add(deck.id);
    _rebuild();
  }

  void _foldDeckOf(TreeNode dropped) {
    final parent = dropped.parent!;
    _expanded.remove(deckId(parent.kind == NodeKind.question ? null : parent.block?.id));
    _expandAll = false;
    _rebuild();
  }

  void _onTap(TreeNode n) {
    if (n.kind == NodeKind.deck) {
      _expandDeck(n);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => Theme(data: arenaTheme(), child: _DetailsSheet(node: n, tree: _tree!, onFold: _foldDeckOf)),
    );
  }

  // ------------------------------------------------------------------ Aufbau

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: arenaTheme(),
      child: Builder(builder: (context) {
        return Scaffold(
          extendBodyBehindAppBar: true,
          backgroundColor: ArenaColors.night,
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('THE TREE', style: ArenaText.label(size: 12)),
              Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ArenaText.heading(size: 16)),
            ]),
            actions: [
              IconButton(
                tooltip: _expandAll ? 'Fold unchosen proposals' : 'Show all unchosen proposals',
                icon: Icon(_expandAll ? Icons.layers_clear_outlined : Icons.layers_outlined),
                onPressed: _layout == null ? null : _toggleAll,
              ),
            ],
          ),
          body: DecoratedBox(
            decoration: const BoxDecoration(gradient: ArenaColors.background),
            child: LayoutBuilder(builder: (context, constraints) {
              _viewport = constraints.biggest;
              return _body();
            }),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
          floatingActionButton: _layout == null
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  ArenaPill(
                    icon: Icons.west,
                    label: 'QUESTION',
                    onPressed: () => _flyTo(_questionView()),
                  ),
                  const SizedBox(width: 12),
                  ArenaPill(
                    icon: Icons.east,
                    label: 'NOW',
                    trailingIcon: true,
                    onPressed: () => _flyToNode(_tree!.focus),
                  ),
                ]).animate().fadeIn(delay: 600.ms, duration: 400.ms).slideY(begin: 0.4),
        );
      }),
    );
  }

  Widget _body() {
    if (_error != null && _layout == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('$_error', textAlign: TextAlign.center, style: ArenaText.body(color: ArenaColors.marble)),
        ),
      );
    }
    final layout = _layout, tree = _tree;
    if (layout == null || tree == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(color: ArenaColors.gold),
          const SizedBox(height: 16),
          Text('Unrolling the scroll…', style: ArenaText.heading(size: 16)),
        ]),
      );
    }

    return InteractiveViewer(
      transformationController: _tc,
      constrained: false,
      minScale: 0.25,
      maxScale: 1.8,
      boundaryMargin: EdgeInsets.symmetric(horizontal: _viewport.width * 0.6, vertical: _viewport.height * 0.6),
      onInteractionStart: (_) => _camera.stop(),
      child: SizedBox.fromSize(
        size: layout.size,
        child: AnimatedBuilder(
          animation: _relayout,
          builder: (context, _) => Stack(clipBehavior: Clip.none, children: [
            const Positioned.fill(child: CustomPaint(painter: StarfieldPainter())),
            Positioned.fill(
              child: CustomPaint(
                painter: TreeEdgesPainter(
                  edges: layout.edges,
                  rectOf: _rectOf,
                  revealOf: _edgeReveal,
                  flow: _flow,
                  repaint: Listenable.merge([_reveal, _flow, _relayout]),
                ),
              ),
            ),
            for (final n in tree.nodes)
              Positioned.fromRect(
                key: ValueKey(n.id),
                rect: _rectOf(n),
                child: TreeNodeCard(node: n, tree: tree, flow: _flow, onTap: () => _onTap(n))
                    .animate(delay: _introPlayed ? Duration.zero : (_introLeadMs + n.depth * _introStepMs).ms)
                    .fadeIn(duration: _nodeFadeMs.ms, curve: Curves.easeOut)
                    .slideX(begin: -0.12, curve: Curves.easeOutBack, duration: _nodeFadeMs.ms)
                    .scaleXY(begin: 0.92, curve: Curves.easeOutBack, duration: _nodeFadeMs.ms),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Details eines Knotens im Bottom Sheet.
class _DetailsSheet extends StatelessWidget {
  const _DetailsSheet({required this.node, required this.tree, required this.onFold});
  final TreeNode node;
  final DiscussionTree tree;
  final void Function(TreeNode) onFold;

  @override
  Widget build(BuildContext context) {
    final accent = ArenaColors.branch(node.colorIndex);
    final children = <Widget>[];

    switch (node.kind) {
      case NodeKind.question:
        children.addAll([
          Text('THE QUESTION', style: ArenaText.label()),
          const SizedBox(height: 8),
          SelectableText(tree.title, style: ArenaText.heading(size: 22)),
          if (tree.rules.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('RULES', style: ArenaText.label(size: 10)),
            const SizedBox(height: 4),
            Text(tree.rules, style: ArenaText.body(color: ArenaColors.marble.withValues(alpha: 0.8))),
          ],
        ]);
      case NodeKind.groundTruth:
        final b = node.block;
        children.addAll([
          Text('GROUND TRUTH · SO FAR', style: ArenaText.label()),
          const SizedBox(height: 8),
          if (b != null) ..._blockBody(context, b, accent),
          const SizedBox(height: 16),
          Row(children: [
            const Icon(Icons.auto_awesome, size: 16, color: ArenaColors.goldGlow),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'This is where the group has converged so far. An AI synthesis of the whole tree will appear here.',
                style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.7)),
              ),
            ),
          ]),
        ]);
      case NodeKind.trunk || NodeKind.forkRoot || NodeKind.forkWinner || NodeKind.dropped:
        final b = node.block!;
        final what = switch (node.kind) {
          NodeKind.trunk => 'CHOSEN',
          NodeKind.forkRoot => 'FORK',
          NodeKind.forkWinner => 'CHOSEN IN FORK',
          _ => 'UNCHOSEN',
        };
        children.addAll([
          Text('ROUND ${romanNumeral(b.round)} · $what',
              style: ArenaText.label(color: node.kind == NodeKind.dropped ? ArenaColors.marble : accent)),
          const SizedBox(height: 8),
          ..._blockBody(context, b, accent),
          if (node.kind == NodeKind.dropped)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  onFold(node);
                },
                icon: const Icon(Icons.unfold_less),
                label: const Text('Fold back into the deck'),
              ),
            ),
        ]);
      case NodeKind.live:
        final br = node.branch!;
        children.addAll([
          Text('ROUND ${romanNumeral(br.round)} · IN PROGRESS', style: ArenaText.label(color: accent)),
          const SizedBox(height: 8),
          Text(switch (br.phase) {
            'suggesting' => 'Proposals are being written. They stay sealed until voting starts.',
            'voting' => 'The table is voting on the proposals below.',
            'forking' => 'A winner was chosen. Voters of other ideas may split off into a fork.',
            _ => br.phase,
          }, style: ArenaText.body(color: ArenaColors.marble.withValues(alpha: 0.85))),
          for (final b in node.blocks) ...[
            const SizedBox(height: 12),
            _MiniBlock(block: b),
          ],
        ]);
      case NodeKind.deck:
        children.add(Text('UNCHOSEN', style: ArenaText.label(color: ArenaColors.marble)));
        for (final b in node.blocks) {
          children.addAll([const SizedBox(height: 12), _MiniBlock(block: b)]);
        }
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }

  List<Widget> _blockBody(BuildContext context, TreeBlock b, Color accent) => [
        SelectableText(b.body, style: ArenaText.body(size: 16, color: ArenaColors.marble)),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.person_outline, size: 16, color: ArenaColors.marble.withValues(alpha: 0.6)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(b.author, style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.75))),
          ),
          const Icon(Icons.spa, size: 16, color: ArenaColors.laurel),
          const SizedBox(width: 4),
          Text('${b.votes}', style: ArenaText.body(size: 13, color: ArenaColors.laurel, weight: FontWeight.w700)),
          IconButton(
            tooltip: 'Report',
            icon: Icon(Icons.flag_outlined, size: 18, color: ArenaColors.marble.withValues(alpha: 0.6)),
            onPressed: () => reportBlockDialog(context, b.id),
          ),
        ]),
      ];
}

class _MiniBlock extends StatelessWidget {
  const _MiniBlock({required this.block});
  final TreeBlock block;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: ArenaColors.marble.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ArenaColors.marble.withValues(alpha: 0.18)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(block.body, style: ArenaText.body(color: ArenaColors.marble.withValues(alpha: 0.9))),
          const SizedBox(height: 8),
          Row(children: [
            Text('ROUND ${romanNumeral(block.round)}',
                style: ArenaText.label(size: 10, color: ArenaColors.marble.withValues(alpha: 0.5))),
            const SizedBox(width: 10),
            Expanded(
              child: Text(block.author,
                  style: ArenaText.body(size: 12, color: ArenaColors.marble.withValues(alpha: 0.6))),
            ),
            const Icon(Icons.spa, size: 14, color: ArenaColors.laurel),
            const SizedBox(width: 3),
            Text('${block.votes}', style: ArenaText.body(size: 12, color: ArenaColors.laurel)),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Report',
              icon: Icon(Icons.flag_outlined, size: 16, color: ArenaColors.marble.withValues(alpha: 0.5)),
              onPressed: () => reportBlockDialog(context, block.id),
            ),
          ]),
        ]),
      );
}
