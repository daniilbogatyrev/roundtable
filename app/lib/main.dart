import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'screens/auth_screen.dart';
import 'screens/session_gate.dart';
import 'screens/set_password_screen.dart';
import 'theme/arena.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  runApp(const RoundtableApp());
}

class RoundtableApp extends StatefulWidget {
  const RoundtableApp({super.key});

  @override
  State<RoundtableApp> createState() => _RoundtableAppState();
}

class _RoundtableAppState extends State<RoundtableApp> {
  late final StreamSubscription<AuthState> _sub;

  /// Über den Link aus der Passwort-Mail gekommen: erst neues Passwort setzen.
  bool _recovering = false;

  @override
  void initState() {
    super.initState();
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
      setState(() {
        if (s.event == AuthChangeEvent.passwordRecovery) _recovering = true;
        if (s.event == AuthChangeEvent.signedOut) _recovering = false;
      });
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = Supabase.instance.client.auth.currentSession != null;
    return MaterialApp(
      title: 'Roundtable',
      debugShowCheckedModeBanner: false,
      theme: arenaTheme(),
      themeMode: ThemeMode.dark,
      home: _recovering
          ? SetPasswordScreen(onDone: () => setState(() => _recovering = false))
          : signedIn
              ? const SessionGate()
              : const AuthScreen(),
    );
  }
}
