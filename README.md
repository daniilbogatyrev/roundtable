# Roundtable

Strukturierte Gruppendiskussion mit Konsens statt Polarisierung. Spieler drücken **PLAY**, werden vom Server mit
3–6 anderen an einen **Table** gelost und bekommen eine Frage aus der Fragenbank. Pro Runde reicht jeder einen
Vorschlag ein, dann wird abgestimmt; der Gewinner wird als **Block** an die Kette gehängt. Unterlegene Ideen können
von mindestens zwei Personen **geforkt** werden (wie Branches in Git). Eigene Tables mit Code gibt es weiterhin.

Hintergrund: `Talk_v2.txt`, `Dror_Docs/`, `Docs/`.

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

Live: https://roundtable.daniil-bogatyrev.workers.dev

```sh
cd app
flutter build web --release --pwa-strategy=none --dart-define-from-file=config.prod.json
npx wrangler deploy                   # liest app/wrangler.jsonc (Ordner build/web, SPA-Routing)
```

`--pwa-strategy=none` ist wichtig: Sonst cacht ein Service Worker die alte Version und Tester sehen Updates nicht.
`app/config.prod.json` (nicht im Repo) enthält URL und Publishable Key des Cloud-Projekts.

### Android

Gradle läuft nicht mit JDK 25+. Flutter ignoriert dabei `JAVA_HOME`, daher einmalig das JDK 17 setzen:

```sh
flutter config --jdk-dir ~/.local/share/mise/installs/java/17.0.2
flutter build apk --release --dart-define-from-file=config.prod.json
```

Die APK (`build/app/outputs/flutter-apk/app-release.apk`) ist mit dem Debug-Schlüssel signiert – reicht für Tester,
nicht für den Play Store.

### Stores

- **F-Droid:** nur Open-Source-Abhängigkeiten, keine Google-Dienste. Vor dem Release `fdroid scanner` laufen lassen.
- **App Store / Play Store:** Meldefunktion (`report_block`), Entfernen von Nutzern (`kick_member`) und
  Konto-Löschung (`delete_my_account`) sind eingebaut. Noch nötig: Nutzungsbedingungen, Datenschutzerklärung.
