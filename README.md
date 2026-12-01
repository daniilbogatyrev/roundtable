# Roundtable

Strukturierte Gruppendiskussion mit Konsens statt Polarisierung. Spieler drücken **PLAY**, werden vom Server mit
3–6 anderen an einen **Table** gelost und bekommen eine Frage aus der Fragenbank. Pro Runde reicht jeder einen
Vorschlag ein, dann wird abgestimmt; der Gewinner wird als **Block** an die Kette gehängt. Unterlegene Ideen können
von mindestens zwei Personen **geforkt** werden (wie Branches in Git). Eigene Tables mit Code gibt es weiterhin.

## Aufbau

- `supabase/migrations` – Schema, Row-Level-Security, Phasen-Engine, Konten, Matchmaking (alle Regeln serverseitig)
- `supabase/tests` – Tests gegen ein Wegwerf-Postgres: `supabase/tests/run.sh` (Docker nötig)
- `app/` – Flutter-App (Web, Android, iOS)
- `tools/bots.mjs` – Bot-Spieler zum Testen allein

## Lokal starten

Die Supabase-CLI läuft über `npx` (Docker nötig). Falls `~/.npm` root gehört: `export npm_config_cache=/tmp/npm-cache`.

```sh
npx supabase start                    # Auth, Datenbank, Realtime, pg_cron, Mailpit
cd app
cp config.example.json config.local.json   # URL http://127.0.0.1:54321 + PUBLISHABLE_KEY aus `supabase status`
flutter run -d chrome --web-port 3210 --dart-define-from-file=config.local.json
```

- Bestätigungs- und Passwort-Mails landen lokal in **Mailpit**: http://127.0.0.1:54324
- Die Web-App muss auf Port **3210** laufen (so steht es in `supabase/config.toml` als Redirect-URL).
- Android-Emulator: als URL `http://10.0.2.2:54321` eintragen.

## Allein testen: Bots

```sh
cd tools && npm install && cd ..
node tools/bots.mjs --url http://127.0.0.1:54321 --key <PUBLISHABLE_KEY> --service <SECRET_KEY> --count 2
```

Die Bots legen bestätigte Konten an, gehen in die PLAY-Schlange und spielen mit (Vorschlag, Stimme, manchmal Fork).
Mit `--code ABC123` treten sie stattdessen einem eigenen Table bei, mit `--rounds 2` schweigen sie ab Runde 3
(dann schließt der Table). `--cleanup` löscht alle Bot-Konten. Der Secret-Key nie in die App oder ins Repo.

## Tests

```sh
supabase/tests/run.sh                 # Engine, Baum, Konten, Matchmaking
cd app && flutter analyze && flutter test
```

## Spielablauf

**PLAY** → Warteschlange (`enqueue`, dann alle 4 s `queue_ping` als Herzschlag) → sobald 6 warten oder mindestens 3
und der Älteste 20 s gewartet hat, bildet `run_matchmaking` einen Table mit einer Frage, die keiner der Spieler
schon hatte. Stellschrauben stehen in `_match_config()`.

`suggesting → voting → forking → suggesting …` Der Server wechselt die Phase (pg_cron alle 10 s, zusätzlich bei
jeder Aktion und wenn ein Client den Ablauf meldet). Vorschläge sind bis zur Abstimmung für andere unsichtbar,
Stimmen bleiben geheim. Gewinnt "None of these", wird dieselbe Position erneut diskutiert. Schlägt in einer Runde
niemand etwas vor, endet der Table.

## Veröffentlichen

### Supabase Cloud

1. Projekt auf supabase.com anlegen, dann:
   ```sh
   npx supabase login
   npx supabase link --project-ref <ref>
   npx supabase db push              # alle Migrationen inkl. pg_cron-Jobs und Fragenbank
   ```
   Projekt: `roundtable` (`coqtegjmhinrvedcsije`, Frankfurt). Das DB-Passwort liegt lokal in
   `supabase/.env.cloud` (nicht im Repo).
2. Auth-URLs stehen in `supabase/config.toml` unter `[remotes.production]`; übertragen mit
   `npx supabase config push`. "Confirm email" ist in der Cloud standardmäßig an, Anonymous Sign-Ins aus.
3. **Eigener SMTP-Server ist Pflicht** (Authentication → Emails → SMTP Settings): Supabases eingebauter Versand
   stellt nur an Team-Mitglieder des Projekts zu. Z. B. Resend oder Brevo (kostenlose Kontingente).

### Web (Cloudflare Workers, statische Assets)

Live: https://roundtable.daniil-bogatyrev.workers.dev (inkl. Rechtstexte unter `/legal/`)

```sh
cd app
flutter build web --release --pwa-strategy=none --no-web-resources-cdn
npx wrangler deploy                   # liest app/wrangler.jsonc (Ordner build/web, SPA-Routing)
```

- `--pwa-strategy=none`: sonst cacht ein Service Worker alte Versionen.
- `--no-web-resources-cdn` + `web/flutter_bootstrap.js`: keine Anfragen an Google-Server (DSGVO).
- Ohne `--dart-define-from-file` baut die App gegen das Cloud-Projekt (Standardwerte in `lib/config.dart`).

### Android

Einmalig: `flutter config --jdk-dir ~/.local/share/mise/installs/java/17.0.2` (Gradle läuft nicht mit JDK 25+).

```sh
flutter build appbundle --release     # für Google Play
flutter build apk --release           # für Tester / GitHub-Release
```

Signiert wird mit dem **Upload-Key** `~/.android-keys/roundtable/upload-keystore.jks`; Passwort und Pfad stehen in
`app/android/key.properties` (nicht im Repo, Sicherung daneben als `key.properties.backup`).
**Beides sicher sichern** (Passwortmanager). Bei Verlust kann der Upload-Key über die Play Console ersetzt werden
(Play App Signing), es dauert aber. Ohne `key.properties` wird mit dem Debug-Schlüssel gebaut (so baut F-Droid).

### iOS

Ohne Mac über Codemagic (`codemagic.yaml`): Repo verbinden, App-Store-Connect-API-Schlüssel als Integration
"Roundtable ASC" anlegen, Bundle-ID `io.github.daniilbogatyrev.roundtable` im Apple-Developer-Konto registrieren.
Jeder Tag `v*` baut und lädt nach TestFlight.

## Neue Version veröffentlichen

1. `app/pubspec.yaml`: `version: 1.0.1+2` (Build-Nummer immer erhöhen) und `appBuild` in `app/lib/config.dart`
   auf dieselbe Nummer setzen (ein Test prüft das).
2. Änderungstext: `fastlane/metadata/android/{en-US,de-DE}/changelogs/<Build-Nummer>.txt`.
3. Commit, `git tag v1.0.1`, `git push --tags`. Die Release-Action spielt erst die Migrationen ein, dann Web und
   Android (Play-Testkanal "internal", APK am GitHub-Release); Codemagic baut iOS; F-Droid findet den Tag selbst.
4. **Migrationen nur additiv** (neue Spalten/Funktionen, nichts umbenennen oder löschen): alte App-Versionen bleiben
   wochenlang im Umlauf. Ist ein Bruch unvermeidbar, `app_settings.min_build` erhöhen – ältere Apps zeigen dann
   "Bitte aktualisieren".

Secrets der Release-Action (GitHub → Settings → Secrets → Actions): `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD`,
`CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, `ANDROID_KEYSTORE_BASE64` (`base64 -w0 upload-keystore.jks`),
`ANDROID_KEYSTORE_PASSWORD`, `PLAY_SERVICE_ACCOUNT_JSON`. Die erste Play-Version muss einmal von Hand in der
Play Console hochgeladen werden, danach übernimmt die Action.

## Moderation

- Melden und Blockieren gibt es an jedem Vorschlag (Fahnen-Symbol). Blockierte Spieler werden ausgeblendet und nie
  mit dem Blockierenden an einen Table gelost.
- Moderator werden: `update profiles set is_admin = true where username = '<name>';` (SQL-Editor im Dashboard).
  Dann erscheint im Profil **Moderation**: Beiträge entfernen, Autoren sperren, Meldungen verwerfen.
  Entfernte Originaltexte stehen in `moderation_log`.
- Wortfilter: Wörter in die Tabelle `blocked_words` eintragen (klein geschrieben); gilt für Vorschläge und Fragen.
- Store-Vorgabe: Meldungen zeitnah (innerhalb von 24 h) bearbeiten.

## Stores

- **Google Play** (25 $ einmalig): neue private Konten brauchen einen geschlossenen Test mit mindestens 12 Testern
  über 14 Tage, bevor die Produktion freigeschaltet wird. Store-Texte und Screenshots: `fastlane/metadata/android/`.
  Konto-Löschung: https://roundtable.daniil-bogatyrev.workers.dev/legal/delete-account.html
- **App Store** (99 $/Jahr): iOS über Codemagic; Datenschutzangaben (Privacy Labels) im App Store Connect ausfüllen.
- **F-Droid**: Repo muss öffentlich sein. Entwurf der Metadaten in `fdroid/`; als Merge Request bei
  https://gitlab.com/fdroid/fdroiddata einreichen. Texte/Screenshots liest F-Droid aus `fastlane/metadata/android/`.
- **Rechtstexte** (`app/web/legal/`): Entwürfe mit Platzhaltern (`[…]`), vor Veröffentlichung ausfüllen und prüfen
  lassen.

## Lizenz

GNU Affero General Public License v3.0 (`LICENSE`). Schriften: Cinzel und Inter unter der SIL Open Font License
(`app/assets/fonts/`).
