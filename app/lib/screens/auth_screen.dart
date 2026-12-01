import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/api.dart';
import '../theme/arena.dart';
import '../util.dart';
import '../widgets/arena_widgets.dart';
import 'session_gate.dart' show LegalLinks, openLink;

enum _Mode { signIn, signUp, forgot, checkInbox }

/// Anmelden, Registrieren und Passwort vergessen.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  _Mode _mode = _Mode.signIn;
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  String? _info;
  bool _needsConfirmation = false;
  bool _agreed = false;

  // Live-Prüfung des Nutzernamens.
  Timer? _debounce;
  bool? _usernameFree;
  String? _usernameError;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _setMode(_Mode m) => setState(() {
        _mode = m;
        _error = null;
        _info = null;
        _needsConfirmation = false;
      });

  void _onUsernameChanged(String v) {
    _debounce?.cancel();
    final err = validateUsername(v);
    setState(() {
      _usernameError = err;
      _usernameFree = null;
    });
    if (err != null) return;
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final free = await Api.usernameAvailable(v);
        if (mounted && _username.text == v) setState(() => _usernameFree = free);
      } catch (_) {}
    });
  }

  String _message(Object e) => e is AuthException ? e.message : '$e'.replaceFirst('Exception: ', '');

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await action();
    } catch (e) {
      final msg = _message(e);
      if (mounted) {
        setState(() {
          _error = msg;
          _needsConfirmation = msg.toLowerCase().contains('not confirmed');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    switch (_mode) {
      case _Mode.signIn:
        if (_email.text.trim().isEmpty || _password.text.isEmpty) return;
        await _run(() => Api.signIn(_email.text, _password.text));
      case _Mode.signUp:
        final err = validateUsername(_username.text);
        if (err != null) return setState(() => _error = err);
        if (_usernameFree == false) return setState(() => _error = 'That name is taken');
        if (!_email.text.contains('@')) return setState(() => _error = 'Enter a valid email');
        if (_password.text.length < 8) return setState(() => _error = 'Password needs at least 8 characters');
        if (!_agreed) return setState(() => _error = 'Please accept the terms of use');
        await _run(() async {
          if (!await Api.usernameAvailable(_username.text)) throw Exception('That name is taken');
          final signedIn = await Api.signUp(username: _username.text, email: _email.text, password: _password.text);
          if (!signedIn && mounted) setState(() => _mode = _Mode.checkInbox);
        });
      case _Mode.forgot:
        if (!_email.text.contains('@')) return setState(() => _error = 'Enter your email');
        await _run(() async {
          await Api.resetPassword(_email.text);
          if (mounted) setState(() => _info = 'If an account exists, a reset link is on its way.');
        });
      case _Mode.checkInbox:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ArenaBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.account_balance, size: 56, color: ArenaColors.gold)
                        .animate()
                        .fadeIn(duration: 500.ms)
                        .scale(begin: const Offset(0.6, 0.6), curve: Curves.easeOutBack, duration: 700.ms),
                    const SizedBox(height: 12),
                    Text('ROUNDTABLE',
                            textAlign: TextAlign.center,
                            style: ArenaText.heading(size: 38, color: ArenaColors.gold, weight: FontWeight.w900))
                        .animate()
                        .fadeIn(delay: 200.ms, duration: 600.ms)
                        .then()
                        .shimmer(duration: 1600.ms, color: ArenaColors.goldGlow),
                    const SizedBox(height: 6),
                    Text('Many voices. One line of thought.',
                        textAlign: TextAlign.center,
                        style: ArenaText.body(size: 15, color: ArenaColors.marble.withValues(alpha: 0.75))),
                    const SizedBox(height: 32),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: KeyedSubtree(key: ValueKey(_mode), child: _form()),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form() {
    if (_mode == _Mode.checkInbox) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Icon(Icons.mark_email_unread_outlined, size: 48, color: ArenaColors.gold),
        const SizedBox(height: 12),
        Text('CHECK YOUR INBOX', textAlign: TextAlign.center, style: ArenaText.heading(size: 20)),
        const SizedBox(height: 8),
        Text(
          'We sent a confirmation link to ${_email.text.trim()}. Open it on this device, then come back and enter.',
          textAlign: TextAlign.center,
          style: ArenaText.body(color: ArenaColors.marble.withValues(alpha: 0.75)),
        ),
        const SizedBox(height: 20),
        Center(child: GoldButton(label: 'I CONFIRMED · ENTER', onPressed: () => _setMode(_Mode.signIn))),
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                    await Api.resendConfirmation(_email.text);
                    if (mounted) setState(() => _info = 'Sent again.');
                  }),
          child: const Text('RESEND EMAIL'),
        ),
        if (_info != null) Text(_info!, textAlign: TextAlign.center, style: ArenaText.body(size: 13, color: ArenaColors.laurel)),
        if (_error != null) Text(_error!, textAlign: TextAlign.center, style: ArenaText.body(size: 13, color: ArenaColors.terracotta)),
      ]);
    }

    final signUp = _mode == _Mode.signUp;
    final forgot = _mode == _Mode.forgot;
    final fieldStyle = ArenaText.body(size: 16, color: ArenaColors.marble);

    Widget? usernameSuffix() {
      if (_username.text.isEmpty || _usernameError != null) return null;
      if (_usernameFree == null) {
        return const Padding(
          padding: EdgeInsets.all(14),
          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return Icon(_usernameFree! ? Icons.check_circle : Icons.cancel,
          color: _usernameFree! ? ArenaColors.laurel : ArenaColors.terracotta);
    }

    return AutofillGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          switch (_mode) {
            _Mode.signUp => 'JOIN THE AGORA',
            _Mode.forgot => 'RESET YOUR PASSWORD',
            _ => 'ENTER THE ARENA',
          },
          textAlign: TextAlign.center,
          style: ArenaText.label(size: 13),
        ),
        const SizedBox(height: 16),
        if (signUp) ...[
          TextField(
            controller: _username,
            onChanged: _onUsernameChanged,
            autofillHints: const [AutofillHints.newUsername],
            style: fieldStyle,
            maxLength: 20,
            decoration: InputDecoration(
              labelText: 'Username',
              helperText: _usernameFree == false ? 'Taken, try another' : 'Shown to other players',
              errorText: _username.text.isEmpty ? null : _usernameError,
              suffixIcon: usernameSuffix(),
            ),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          style: fieldStyle,
          decoration: const InputDecoration(labelText: 'Email'),
          onSubmitted: (_) => _submit(),
        ),
        if (!forgot) ...[
          const SizedBox(height: 14),
          TextField(
            controller: _password,
            obscureText: !_showPassword,
            autofillHints: [signUp ? AutofillHints.newPassword : AutofillHints.password],
            style: fieldStyle,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: signUp ? 'At least 8 characters' : null,
              suffixIcon: IconButton(
                icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showPassword = !_showPassword),
              ),
            ),
          ),
        ],
        if (signUp) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(value: _agreed, onChanged: (v) => setState(() => _agreed = v ?? false)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('I agree to the ', style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.8))),
                  _InlineLink('Terms of Use', termsUrl),
                  Text(' and the ', style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.8))),
                  _InlineLink('Privacy Policy', privacyUrl),
                  Text('. No insults, hate or harassment.',
                      style: ArenaText.body(size: 13, color: ArenaColors.marble.withValues(alpha: 0.8))),
                ]),
              ),
            ),
          ]),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center, style: ArenaText.body(size: 13, color: ArenaColors.terracotta)),
          if (_needsConfirmation)
            TextButton(
              onPressed: () => _run(() async {
                await Api.resendConfirmation(_email.text);
                if (mounted) setState(() => _info = 'Confirmation email sent again.');
              }),
              child: const Text('RESEND CONFIRMATION'),
            ),
        ],
        if (_info != null) ...[
          const SizedBox(height: 12),
          Text(_info!, textAlign: TextAlign.center, style: ArenaText.body(size: 13, color: ArenaColors.laurel)),
        ],
        const SizedBox(height: 20),
        Center(
          child: GoldButton(
            label: switch (_mode) {
              _Mode.signUp => 'CREATE ACCOUNT',
              _Mode.forgot => 'SEND RESET LINK',
              _ => 'ENTER',
            },
            busy: _busy,
            onPressed: _submit,
          ),
        ),
        const SizedBox(height: 16),
        if (_mode == _Mode.signIn) ...[
          TextButton(onPressed: () => _setMode(_Mode.signUp), child: const Text('NEW HERE? CREATE AN ACCOUNT')),
          TextButton(
            onPressed: () => _setMode(_Mode.forgot),
            child: Text('FORGOT PASSWORD',
                style: ArenaText.label(size: 11, color: ArenaColors.marble.withValues(alpha: 0.6))),
          ),
        ] else
          TextButton(onPressed: () => _setMode(_Mode.signIn), child: const Text('I ALREADY HAVE AN ACCOUNT')),
        const SizedBox(height: 8),
        const LegalLinks(),
      ]),
    );
  }
}

class _InlineLink extends StatelessWidget {
  const _InlineLink(this.text, this.url);
  final String text;
  final String url;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => openLink(url),
        child: Text(text,
            style: ArenaText.body(size: 13, color: ArenaColors.gold, weight: FontWeight.w600)
                .copyWith(decoration: TextDecoration.underline, decorationColor: ArenaColors.gold)),
      );
}
