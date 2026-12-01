import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/api.dart';
import '../theme/arena.dart';
import '../widgets/arena_widgets.dart';

/// Neues Passwort setzen, nachdem man über den Link aus der Reset-Mail gekommen ist.
class SetPasswordScreen extends StatefulWidget {
  const SetPasswordScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<SetPasswordScreen> createState() => _SetPasswordScreenState();
}

class _SetPasswordScreenState extends State<SetPasswordScreen> {
  final _c = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_c.text.length < 8) return setState(() => _error = 'At least 8 characters');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.setPassword(_c.text);
      widget.onDone();
    } catch (e) {
      setState(() => _error = e is AuthException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ArenaBackground(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Icon(Icons.lock_reset, size: 48, color: ArenaColors.gold),
                    const SizedBox(height: 12),
                    Text('CHOOSE A NEW PASSWORD', textAlign: TextAlign.center, style: ArenaText.heading(size: 20)),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _c,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      style: ArenaText.body(size: 16, color: ArenaColors.marble),
                      decoration: InputDecoration(labelText: 'New password', errorText: _error),
                      onSubmitted: (_) => _save(),
                    ),
                    const SizedBox(height: 20),
                    Center(child: GoldButton(label: 'SAVE', busy: _busy, onPressed: _save)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}
