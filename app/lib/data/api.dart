import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get sb => Supabase.instance.client;
String get myId => sb.auth.currentUser!.id;

/// Dünne Schicht über den RPC-Funktionen des Backends. Alle Spielregeln liegen serverseitig.
class Api {
  static Future<void> signInAnonymously(String name) =>
      sb.auth.signInAnonymously(data: {'display_name': name.trim()});

  /// Erstellt einen Table und gibt die ID des Haupt-Branches zurück.
  static Future<String> createTable({
    required String title,
    String rules = '',
    int suggestionSecs = 300,
    int votingSecs = 600,
    int forkSecs = 60,
    int minPlayers = 3,
    bool isPublic = false,
  }) async {
    final t = await sb.rpc('create_table', params: {
      'p_title': title,
      'p_rules': rules,
      'p_suggestion_secs': suggestionSecs,
      'p_voting_secs': votingSecs,
      'p_fork_secs': forkSecs,
      'p_min_players': minPlayers,
      'p_is_public': isPublic,
    });
    return joinTable((t as Map)['join_code'] as String);
  }

  static Future<String> joinTable(String code) async =>
      (await sb.rpc('join_table', params: {'p_code': code})) as String;

  static Future<void> startTable(String branch) => sb.rpc('start_table', params: {'p_branch': branch});
  static Future<void> submitBlock(String branch, String body) =>
      sb.rpc('submit_block', params: {'p_branch': branch, 'p_body': body});
  static Future<void> castVote(String branch, String block) =>
      sb.rpc('cast_vote', params: {'p_branch': branch, 'p_block': block});
  static Future<void> joinFork(String branch, String block) =>
      sb.rpc('join_fork', params: {'p_branch': branch, 'p_block': block});
  static Future<void> leaveBranch(String branch) => sb.rpc('leave_branch', params: {'p_branch': branch});
  static Future<void> kickMember(String branch, String user) =>
      sb.rpc('kick_member', params: {'p_branch': branch, 'p_user': user});
  static Future<void> reportBlock(String block, String reason) =>
      sb.rpc('report_block', params: {'p_block': block, 'p_reason': reason});
  static Future<String> advance(String branch) async =>
      (await sb.rpc('advance_branch', params: {'p_branch': branch})) as String;

  static Future<List<Map<String, dynamic>>> chain(String branch) async =>
      List<Map<String, dynamic>>.from(await sb.rpc('get_chain', params: {'p_branch': branch}) as List);

  /// Alle Branches, in denen ich sitze, samt Titel und Join-Code.
  static Future<List<Map<String, dynamic>>> myBranches() async => List<Map<String, dynamic>>.from(
        await sb
            .from('branch_members')
            .select('branch_id, branches(id, phase, round, origin_block_id, tables(title, join_code))')
            .eq('user_id', myId),
      );

  static Future<List<Map<String, dynamic>>> publicTables() async => List<Map<String, dynamic>>.from(
        await sb.from('tables').select('title, join_code, min_players').eq('is_public', true).order('created_at'),
      );

  static Future<Map<String, dynamic>> table(String id) async =>
      Map<String, dynamic>.from(await sb.from('tables').select().eq('id', id).single());

  static Future<int> memberCount(String branch) async =>
      (await sb.from('branch_members').select('user_id').eq('branch_id', branch)).length;

  static Future<Map<String, String>> myVote(String branch, int round) async {
    final rows = await sb.from('votes').select('block_id').eq('branch_id', branch).eq('round', round);
    return {for (final r in rows) 'block_id': r['block_id'] as String};
  }

  static Future<String?> myForkChoice(String branch, int round) async {
    final rows = await sb.from('fork_choices').select('block_id').eq('branch_id', branch).eq('round', round);
    return rows.isEmpty ? null : rows.first['block_id'] as String;
  }

  static Future<Map<String, String>> names(Iterable<String> ids) async {
    if (ids.isEmpty) return {};
    final rows = await sb.from('profiles').select('id, display_name').inFilter('id', ids.toSet().toList());
    return {for (final r in rows) r['id'] as String: r['display_name'] as String};
  }
}
