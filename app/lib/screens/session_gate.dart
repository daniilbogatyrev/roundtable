import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/api.dart';
import '../theme/arena.dart';
import '../widgets/arena_widgets.dart';
import 'home_screen.dart';

enum _Gate { loading, update, suspended, terms, ok, error }

/// Prüft nach der Anmeldung, ob gespielt werden darf: App aktuell genug, Konto nicht gesperrt,
/// Nutzungsbedingungen akzeptiert. Erst dann geht es in die Agora.
class SessionGate extends StatefulWidget {
  const SessionGate({super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  _Gate _gate = _Gate.loading;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => _gate = _Gate.loading);
    try {
      final results = await Future.wait([Api.clientConfig(), Api.myProfile()]);
      final config = results[0]!;
      final profile = results[1];
      const build = appBuild;
      final minBuild = (config['min_build'] as num?)?.toInt() ?? 0;
      await Api.loadBlocked();
      if (!mounted) return;
      setState(() {
        if (build < minBuild) {
          _gate = _Gate.update;
        } else if (profile?['banned_at'] != null) {
          _gate = _Gate.suspended;
        } else if (profile != null && profile['terms_accepted_at'] == null) {
          _gate = _Gate.terms;
        } else {
          _gate = _Gate.ok;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _gate = _Gate.error;
          _error = e;
        });
      }
    }
  }

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      await Api.acceptTerms();
      await _check();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_gate == _Gate.ok) return const HomeScreen();
    return Scaffold(
      body: ArenaBackground(
        child: SafeArea(
          child: ConstrainedBox(
            constraints: const BoxConstraints.expand(),
            child: switch (_gate) {
              _Gate.loading => const Center(child: CircularProgressIndicator()),
              _Gate.update => ArenaNotice(
                  icon: Icons.system_update,
                  title: 'Time for an update',
                  text: kIsWeb
                      ? 'A new version of Roundtable is available. Reload the page to continue.'
                      : 'This version of Roundtable is too old to join the tables. Please update it in your app store.',
                  action: GoldButton(label: kIsWeb ? 'RELOAD' : 'TRY AGAIN', onPressed: _check),
                ),
              _Gate.suspended => ArenaNotice(
                  icon: Icons.gavel,
                  title: 'Your account is suspended',
                  text: 'A moderator suspended this account for breaking the terms of use. '
                      'You can still delete your account in the profile.',
                  action: ArenaPill(label: 'SIGN OUT', icon: Icons.logout, onPressed: () => sb.auth.signOut()),
                ),
              _Gate.terms => ArenaNotice(
                  icon: Icons.handshake_outlined,
                  title: 'Before you take a seat',
                  text: 'Roundtable is a place for respectful disagreement. There is zero tolerance for '
                      'insults, hate or harassment. Reported content is reviewed, and accounts that break '
                      'the rules are suspended.',
                  action: Column(children: [
                    Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                      TextButton(onPressed: () => openLink(termsUrl), child: const Text('TERMS OF USE')),
                      TextButton(onPressed: () => openLink(privacyUrl), child: const Text('PRIVACY POLICY')),
                    ]),
                    const SizedBox(height: 12),
                    GoldButton(label: 'I AGREE', busy: _busy, onPressed: _accept),
                  ]),
                ),
              _Gate.error => ArenaNotice(
                  icon: Icons.cloud_off,
                  title: 'Cannot reach the agora',
                  text: '$_error',
                  action: GoldButton(label: 'TRY AGAIN', onPressed: _check),
                ),
              _Gate.ok => const SizedBox.shrink(),
            },
          ),
        ),
      ),
    );
  }
}

/// Öffnet einen Link im Browser (Rechtstexte, Quellcode).
Future<void> openLink(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Zeile mit den Rechts-Links (Profil, Anmeldung).
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) {
    final style = ArenaText.label(size: 10, color: ArenaColors.marble.withValues(alpha: 0.55));
    Widget link(String label, String url) =>
        TextButton(onPressed: () => openLink(url), child: Text(label, style: style));
    return Wrap(alignment: WrapAlignment.center, children: [
      link('TERMS', termsUrl),
      link('PRIVACY', privacyUrl),
      link('IMPRINT', imprintUrl),
      link('SOURCE CODE', sourceCodeUrl),
    ]);
  }
}
