import 'package:flutter/material.dart';

import '../data/api.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    if (_name.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.signInAnonymously(_name.text);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Roundtable', style: t.displaySmall, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text('Many voices, one conversation.', textAlign: TextAlign.center, style: t.bodyLarge),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _name,
                    maxLength: 40,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _go(),
                    decoration: const InputDecoration(labelText: 'Your name', border: OutlineInputBorder()),
                  ),
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy ? null : _go,
                    child: _busy
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Continue'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
