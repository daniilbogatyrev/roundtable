/// Verbindung zum Backend. Standard ist das öffentliche Cloud-Projekt, damit ein Build ohne
/// weitere Angaben funktioniert (so baut auch F-Droid). Der Publishable Key ist öffentlich
/// gedacht; alle Regeln setzt der Server per Row-Level-Security durch.
///
/// Lokal gegen `npx supabase start`:
///   flutter run --dart-define-from-file=config.local.json
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://coqtegjmhinrvedcsije.supabase.co',
);
const supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_2qupDanujga_hqMj_9wkqg_VaA1N-4q',
);

/// Öffentliche Web-Adresse (Web-App und Rechtstexte unter /legal/).
const webBaseUrl = 'https://roundtable.daniil-bogatyrev.workers.dev';
const termsUrl = '$webBaseUrl/legal/terms.html';
const privacyUrl = '$webBaseUrl/legal/privacy.html';
const accountDeletionUrl = '$webBaseUrl/legal/delete-account.html';
const imprintUrl = '$webBaseUrl/legal/imprint.html';

/// Quellcode (AGPL-3.0 verlangt, ihn Nutzern des Dienstes anzubieten).
const sourceCodeUrl = 'https://github.com/daniilbogatyrev/roundtable';

/// Build-Nummer dieser App-Version. Muss mit der Zahl nach dem "+" in pubspec.yaml
/// übereinstimmen (ein Test prüft das). Der Server kann über app_settings.min_build
/// ältere Versionen zum Aktualisieren auffordern.
const appBuild = 1;
