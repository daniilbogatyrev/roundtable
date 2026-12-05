import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../util.dart';

SupabaseClient get sb => Supabase.instance.client;
String get myId => sb.auth.currentUser!.id;

/// Dünne Schicht über den RPC-Funktionen des Backends. Alle Spielregeln liegen serverseitig.
class Api {
  // ---------------------------------------------------------------- Konto

  /// Wohin Bestätigungs- und Passwort-Mails zurückspringen: im Web die eigene Seite,
  /// in der App der Deep Link aus dem AndroidManifest.
  static String get _authRedirect => kIsWeb ? Uri.base.origin : 'io.github.daniilbogatyrev.roundtable://login-callback';

  /// Registriert ein Konto. Liefert true, wenn sofort eine Sitzung besteht, false, wenn die
  /// E-Mail erst bestätigt werden muss.
  static Future<bool> signUp({required String username, required String email, required String password}) async {
    final r = await sb.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'username': normalizeUsername(username), 'terms_accepted': true},
      emailRedirectTo: _authRedirect,
    );
    return r.session != null;
  }

  static Future<void> signIn(String email, String password) =>
      sb.auth.signInWithPassword(email: email.trim(), password: password);

  static Future<void> resendConfirmation(String email) =>
      sb.auth.resend(type: OtpType.signup, email: email.trim(), emailRedirectTo: _authRedirect);

  static Future<void> resetPassword(String email) =>
      sb.auth.resetPasswordForEmail(email.trim(), redirectTo: _authRedirect);

  static Future<void> setPassword(String password) => sb.auth.updateUser(UserAttributes(password: password));

  static Future<bool> usernameAvailable(String username) async =>
      (await sb.rpc('username_available', params: {'p_username': normalizeUsername(username)})) as bool;

  static Future<Map<String, dynamic>?> myProfile() async {
    final rows = await sb
        .from('profiles')
        .select('username, display_name, is_admin, banned_at, terms_accepted_at')
        .eq('id', myId)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<void> updateDisplayName(String name) => sb.rpc('update_display_name', params: {'p_name': name});

  /// Löscht das Konto endgültig und meldet ab.
  static Future<void> deleteAccount() async {
    await sb.rpc('delete_my_account');
    await sb.auth.signOut();
  }

  static Future<void> acceptTerms() => sb.rpc('accept_terms');

  /// Einstellungen, die der Server vorgibt (z. B. Mindest-Build der App).
  static Future<Map<String, dynamic>> clientConfig() async =>
      Map<String, dynamic>.from(await sb.rpc('client_config') as Map);

  // ---------------------------------------------------------------- Blockieren

  /// IDs der Spieler, die ich blockiert habe. Wird beim Start geladen; ihre Beiträge
  /// werden in der App ausgeblendet.
  static final Set<String> blockedIds = {};

  static Future<void> loadBlocked() async {
    final rows = await sb.from('user_blocks').select('blocked_id').eq('blocker_id', myId);
    blockedIds
      ..clear()
      ..addAll(rows.map((r) => r['blocked_id'] as String));
  }

  /// Blockiert den Autor eines Beitrags, ohne dass die App wissen muss, wer es ist.
  static Future<void> blockAuthor(String blockId) async {
    await sb.rpc('block_author', params: {'p_block': blockId});
    await loadBlocked();
  }

  static Future<void> unblockUser(String userId) async {
    await sb.rpc('unblock_user', params: {'p_user': userId});
    blockedIds.remove(userId);
  }

  /// Blockierte Spieler mit Namen (für das Profil).
  static Future<List<({String id, String name})>> blockedUsers() async {
    await loadBlocked();
    final names = await Api.names(blockedIds);
    return [for (final id in blockedIds) (id: id, name: names[id] ?? '?')];
  }

  /// Markiert Beiträge blockierter Spieler: Text ersetzt, Flag 'blocked' gesetzt.
  static List<Map<String, dynamic>> maskBlocked(List<Map<String, dynamic>> rows) => [
        for (final r in rows)
          if (blockedIds.contains(r['author_id']))
            {...r, 'body': 'Hidden: you blocked this player.', 'blocked': true}
          else
            r,
      ];

  // ---------------------------------------------------------------- Moderation (nur Admins)

  static Future<List<Map<String, dynamic>>> moderationQueue() async =>
      List<Map<String, dynamic>>.from(await sb.rpc('moderation_queue') as List);

  /// [action]: 'remove', 'ban' oder 'dismiss'.
  static Future<void> moderate(String blockId, String action) =>
      sb.rpc('moderate', params: {'p_block': blockId, 'p_action': action});

  // ---------------------------------------------------------------- Matchmaking

  static Future<void> enqueue() => sb.rpc('enqueue');
  static Future<void> leaveQueue() => sb.rpc('leave_queue');

  /// Herzschlag in der Warteschlange: {queued, waiting, matched_branch_id}.
  static Future<Map<String, dynamic>> queuePing() async =>
      Map<String, dynamic>.from(await sb.rpc('queue_ping') as Map);

  static Future<String?> randomQuestion() async => await sb.rpc('random_question') as String?;

  static Future<List<String>> memberIds(String branch) async =>
      [for (final r in await sb.from('branch_members').select('user_id').eq('branch_id', branch)) r['user_id'] as String];

  // ---------------------------------------------------------------- Tables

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

  /// Alle sichtbaren Blöcke eines Tables (über alle Branches) für die Baumansicht.
  static Future<List<Map<String, dynamic>>> tableTree(String table) async =>
      List<Map<String, dynamic>>.from(await sb.rpc('get_table_tree', params: {'p_table': table}) as List);

  static Future<List<Map<String, dynamic>>> chain(String branch) async =>
      List<Map<String, dynamic>>.from(await sb.rpc('get_chain', params: {'p_branch': branch}) as List);

  /// Alle Branches, in denen ich sitze, samt Titel und Join-Code.
  static Future<List<Map<String, dynamic>>> myBranches() async => List<Map<String, dynamic>>.from(
        await sb
            .from('branch_members')
            .select('branch_id, branches(id, phase, round, origin_block_id, tables(id, title, join_code))')
            .eq('user_id', myId),
      );

  /// Öffentliche Tables samt Phase ihres Haupt-Branches (für PLAY und die Arena-Liste).
  static Future<List<Map<String, dynamic>>> openArenas() async {
    final rows = await sb
        .from('tables')
        .select('id, title, join_code, min_players, created_at, branches(phase, round, origin_block_id)')
        .eq('is_public', true)
        .order('created_at', ascending: false)
        .limit(50);
    return [
      for (final r in rows)
        {
          ...r,
          'main': (r['branches'] as List).cast<Map<String, dynamic>>().where((b) => b['origin_block_id'] == null).firstOrNull,
        }
    ];
  }

  static Future<String?> myName() async {
    final p = await myProfile();
    return p == null ? null : (p['display_name'] as String?) ?? (p['username'] as String?);
  }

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
