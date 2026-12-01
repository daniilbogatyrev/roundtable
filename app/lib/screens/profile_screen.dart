import 'package:flutter/material.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../widgets/arena_widgets.dart';

/// Eigenes Profil: Anzeigename ändern, abmelden, Konto löschen.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  String? _username;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    Api.myProfile().then((p) {
      if (!mounted || p == null) return;
      setState(() {
        _username = p['username'] as String?;
        _name.text = (p['display_name'] as String?) ?? '';
      });
    });
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      await Api.updateDisplayName(_name.text);
      if (mounted) _snack('Saved');
    } catch (e) {
      if (mounted) _snack('$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    Navigator.of(context).popUntil((r) => r.isFirst);
    await sb.auth.signOut();
  }

  Future<void> _delete() async {
    final confirm = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: ArenaColors.terracotta, size: 36),
          title: const Text('Delete your account?', textAlign: TextAlign.center),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
              'Your account and profile are removed for good. Your past proposals stay in the trees, '
              'but without your name. Type your username to confirm.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: confirm,
              onChanged: (_) => setDialog(() {}),
              decoration: InputDecoration(hintText: _username),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ArenaColors.terracotta, foregroundColor: ArenaColors.marble),
              onPressed: confirm.text.trim().toLowerCase() == _username ? () => Navigator.pop(context, true) : null,
              child: const Text('DELETE FOREVER'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final nav = Navigator.of(context);
      await Api.deleteAccount();
      nav.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) _snack('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = sb.auth.currentUser;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('PROFILE')),
      body: ArenaBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 40), children: [
                Center(child: PlayerToken(name: _name.text.isEmpty ? (_username ?? '?') : _name.text, size: 96, me: true)),
                const SizedBox(height: 14),
                Text('@${_username ?? '…'}', textAlign: TextAlign.center, style: ArenaText.heading(size: 22)),
                Text(user?.email ?? '',
                    textAlign: TextAlign.center,
                    style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.55))),
                const SizedBox(height: 32),
                TextField(
                  controller: _name,
                  maxLength: 40,
                  style: ArenaText.body(size: 16, color: ArenaColors.marble),
                  decoration: const InputDecoration(labelText: 'Display name', helperText: 'Shown at the table'),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 12),
                Center(child: GoldButton(label: 'SAVE', busy: _saving, onPressed: _save)),
                const SizedBox(height: 40),
                Center(child: ArenaPill(label: 'SIGN OUT', icon: Icons.logout, onPressed: _signOut)),
                const SizedBox(height: 16),
                Center(
                  child: ArenaPill(
                    label: 'DELETE ACCOUNT',
                    icon: Icons.delete_forever_outlined,
                    color: ArenaColors.terracotta,
                    onPressed: _username == null ? null : _delete,
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
