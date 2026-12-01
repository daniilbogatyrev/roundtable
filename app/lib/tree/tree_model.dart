/// Datenmodell der Baumansicht: aus den flachen Blöcken und Branches eines Tables wird ein
/// Baum mit der Frage als Wurzel, dem Hauptstrang als Stamm und Forks als Seitenäste.
library;

enum NodeKind { question, trunk, forkRoot, forkWinner, deck, dropped, live, groundTruth }

const liveTreePhases = {'suggesting', 'voting', 'forking'};

class TreeBlock {
  const TreeBlock({
    required this.id,
    required this.branchId,
    required this.parentId,
    required this.authorId,
    required this.author,
    required this.body,
    required this.round,
    required this.status,
    required this.votes,
    required this.createdAt,
  });

  factory TreeBlock.fromJson(Map<String, dynamic> j) => TreeBlock(
        id: j['id'] as String,
        branchId: j['branch_id'] as String,
        parentId: j['parent_block_id'] as String?,
        authorId: j['author_id'] as String?,
        author: (j['display_name'] as String?) ?? '?',
        body: j['body'] as String,
        round: j['round'] as int,
        status: j['status'] as String,
        votes: (j['votes_count'] as int?) ?? 0,
        createdAt: DateTime.parse(j['created_at'] as String),
      );

  final String id;
  final String branchId;
  final String? parentId;
  final String? authorId;
  final String author;
  final String body;
  final int round;
  final String status; // proposed | winner | forked | dropped
  final int votes;
  final DateTime createdAt;
}

class TreeBranch {
  const TreeBranch({
    required this.id,
    required this.originBlockId,
    required this.headBlockId,
    required this.phase,
    required this.round,
    required this.createdAt,
    this.phaseEndsAt,
  });

  factory TreeBranch.fromJson(Map<String, dynamic> j) => TreeBranch(
        id: j['id'] as String,
        originBlockId: j['origin_block_id'] as String?,
        headBlockId: j['head_block_id'] as String?,
        phase: j['phase'] as String,
        round: j['round'] as int,
        createdAt: DateTime.parse(j['created_at'] as String),
        phaseEndsAt: j['phase_ends_at'] == null ? null : DateTime.parse(j['phase_ends_at'] as String).toLocal(),
      );

  final String id;
  final String? originBlockId;
  final String? headBlockId;
  final String phase;
  final int round;
  final DateTime createdAt;
  final DateTime? phaseEndsAt;

  bool get isMain => originBlockId == null;
  bool get isLive => liveTreePhases.contains(phase);
}

class TreeNode {
  TreeNode(this.id, this.kind, {this.block, this.blocks = const [], this.branch, this.colorIndex = -1});

  final String id;
  final NodeKind kind;

  /// Der Block dieses Knotens (bei groundTruth: der aktuelle Kopf des Stamms).
  final TreeBlock? block;

  /// Gestapelte Blöcke (deck: nicht gewählte Vorschläge, live: Vorschläge der laufenden Runde).
  final List<TreeBlock> blocks;

  /// Branch, zu dem der Knoten gehört (live-Knoten und Blöcke mit bekanntem Branch).
  final TreeBranch? branch;

  /// -1 = Hauptstrang (Gold), sonst Index in [ArenaColors.forks].
  final int colorIndex;

  /// Liegt auf dem Branch, in dem der Nutzer gerade sitzt.
  bool mine = false;

  /// Platzhalter für die spätere KI-Synthese am Ground-Truth-Knoten.
  String? synthesis;

  TreeNode? parent;
  int depth = 0;

  /// Der Nachfolger, der geradeaus weiterläuft (gleicher Strang).
  TreeNode? main;

  /// Abzweigungen: Forks und nicht gewählte Vorschläge.
  final List<TreeNode> others = [];

  Iterable<TreeNode> get children sync* {
    if (main != null) yield main!;
    yield* others;
  }

  bool get isDropLike => kind == NodeKind.deck || kind == NodeKind.dropped;
}

class DiscussionTree {
  DiscussionTree({
    required this.title,
    required this.rules,
    required this.root,
    required this.nodes,
    required this.focus,
    required this.maxDepth,
  });

  /// Die Frage des Tables (Wurzelknoten).
  final String title;
  final String rules;

  final TreeNode root;

  /// Alle Knoten in Vorordnung (Eltern vor Kindern).
  final List<TreeNode> nodes;

  /// Wohin die Kamera beim Öffnen fährt: der eigene laufende Strang, sonst die Ground Truth.
  final TreeNode focus;
  final int maxDepth;

  TreeNode? byId(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }
}

String deckId(String? parentBlockId) => 'deck:${parentBlockId ?? 'root'}';

DiscussionTree buildTree({
  required String title,
  String rules = '',
  required List<TreeBlock> blocks,
  required List<TreeBranch> branches,
  String? myBranchId,
  Set<String> expandedDecks = const {},
  bool expandAll = false,
}) {
  final byId = {for (final b in blocks) b.id: b};
  final branchById = {for (final b in branches) b.id: b};
  TreeBranch? mainBranch;
  for (final b in branches) {
    if (b.isMain) mainBranch = b;
  }
  final forks = branches.where((b) => !b.isMain).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final colorOf = <String, int>{
    if (mainBranch != null) mainBranch.id: -1,
    for (var i = 0; i < forks.length; i++) forks[i].id: i,
  };
  int color(String? branchId) => colorOf[branchId] ?? -1;

  // Kinder je Elternblock (null = Wurzel). Offene Vorschläge hängen am live-Knoten ihres Branches.
  final childrenOf = <String?, List<TreeBlock>>{};
  final proposedOf = <String, List<TreeBlock>>{};
  for (final b in blocks) {
    if (b.status == 'proposed') {
      (proposedOf[b.branchId] ??= []).add(b);
      continue;
    }
    final parent = byId.containsKey(b.parentId) ? b.parentId : null;
    (childrenOf[parent] ??= []).add(b);
  }
  int byTime(TreeBlock a, TreeBlock b) {
    final r = a.round.compareTo(b.round);
    return r != 0 ? r : a.createdAt.compareTo(b.createdAt);
  }

  for (final l in childrenOf.values) {
    l.sort(byTime);
  }
  for (final l in proposedOf.values) {
    l.sort(byTime);
  }

  final root = TreeNode('question', NodeKind.question, branch: mainBranch);

  TreeNode liveNode(TreeBranch br) => TreeNode('live:${br.id}', NodeKind.live,
      blocks: proposedOf[br.id] ?? const [], branch: br, colorIndex: color(br.id));

  void build(TreeNode node, String? blockId, TreeBranch? lane) {
    final kids = childrenOf[blockId] ?? const <TreeBlock>[];

    // Geradeaus: der Gewinner desselben Strangs.
    TreeBlock? winner;
    final forkRoots = <TreeBlock>[];
    final dropped = <TreeBlock>[];
    for (final k in kids) {
      if (k.status == 'winner' && winner == null && (lane == null || k.branchId == lane.id)) {
        winner = k;
      } else if (k.status == 'forked') {
        forkRoots.add(k);
      } else if (k.status == 'dropped') {
        dropped.add(k);
      } else if (k.status == 'winner') {
        // Sollte nicht vorkommen; als Abzweigung zeigen statt zu verschlucken.
        forkRoots.add(k);
      }
    }

    if (winner != null) {
      final isMain = branchById[winner.branchId]?.isMain ?? true;
      final child = TreeNode(winner.id, isMain ? NodeKind.trunk : NodeKind.forkWinner,
          block: winner, branch: branchById[winner.branchId], colorIndex: color(winner.branchId));
      node.main = child;
      build(child, winner.id, lane);
    } else if (lane != null && lane.headBlockId == blockId) {
      // Kopf des Strangs: auf dem Hauptstrang folgt die Ground Truth, danach ggf. die laufende Runde.
      var tail = node;
      if (lane.isMain && blockId != null) {
        final truth = TreeNode('truth', NodeKind.groundTruth, block: byId[blockId], branch: lane);
        node.main = truth;
        tail = truth;
      }
      if (lane.isLive) tail.main = liveNode(lane);
    }

    for (final f in forkRoots) {
      final br = branchById[f.branchId];
      final child = TreeNode(f.id, f.status == 'forked' ? NodeKind.forkRoot : NodeKind.forkWinner,
          block: f, branch: br, colorIndex: color(f.branchId));
      node.others.add(child);
      build(child, f.id, br);
    }

    if (dropped.isNotEmpty) {
      final id = deckId(blockId);
      if (expandAll || expandedDecks.contains(id)) {
        for (final d in dropped) {
          node.others.add(TreeNode(d.id, NodeKind.dropped,
              block: d, branch: branchById[d.branchId], colorIndex: color(d.branchId)));
        }
      } else {
        node.others.add(TreeNode(id, NodeKind.deck, blocks: dropped, colorIndex: node.colorIndex));
      }
    }
  }

  build(root, null, mainBranch);

  // Tiefe, Eltern, Vorordnung.
  final nodes = <TreeNode>[];
  var maxDepth = 0;
  void walk(TreeNode n, TreeNode? parent, int depth) {
    n.parent = parent;
    n.depth = depth;
    if (depth > maxDepth) maxDepth = depth;
    nodes.add(n);
    for (final c in n.children) {
      walk(c, n, depth + 1);
    }
  }

  walk(root, null, 0);

  // Eigenen Strang markieren und Kameraziel wählen.
  TreeNode? focus;
  final myBranch = branchById[myBranchId];
  for (final n in nodes) {
    final onMine = myBranch != null &&
        ((n.kind == NodeKind.live && n.branch?.id == myBranch.id) ||
            ((n.kind == NodeKind.trunk || n.kind == NodeKind.forkRoot || n.kind == NodeKind.forkWinner) &&
                n.block?.branchId == myBranch.id));
    n.mine = onMine;
  }
  if (myBranch != null) {
    focus = nodes.where((n) => n.kind == NodeKind.live && n.branch?.id == myBranch.id).firstOrNull ??
        (myBranch.isMain ? nodes.where((n) => n.kind == NodeKind.groundTruth).firstOrNull : null) ??
        nodes.where((n) => n.block?.id == myBranch.headBlockId && n.block != null).firstOrNull;
  }
  focus ??= nodes.where((n) => n.kind == NodeKind.groundTruth).firstOrNull ?? root;

  return DiscussionTree(title: title, rules: rules, root: root, nodes: nodes, focus: focus, maxDepth: maxDepth);
}
