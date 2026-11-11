# Roundtable

Strukturierte Gruppendiskussion mit Konsens statt Polarisierung. Ein Host eröffnet einen **Table**; alle reichen
pro Runde einen Vorschlag ein, dann wird abgestimmt. Der Gewinner wird als **Block** an die **Kette** gehängt.
Unterlegene Ideen können von mindestens zwei Personen **geforkt** werden (wie Branches in Git).

Hintergrund: `Talk_v2.txt`, `Dror_Docs/`, `Docs/`.

## Aufbau

- `supabase/migrations` – Schema, Row-Level-Security, Phasen-Engine (alle Regeln serverseitig)
- `supabase/tests` – Engine-Tests gegen ein Wegwerf-Postgres: `supabase/tests/run.sh` (Docker nötig)
- `app/` – Flutter-App (iOS, Android)

## Lokal starten

```sh
npx supabase start            # gibt API-URL und anon/publishable key aus
cd app
flutter run \
  --dart-define=SUPABASE_URL=http://10.0.2.2:54321 \
  --dart-define=SUPABASE_ANON_KEY=<key>
```

(`10.0.2.2` ist vom Android-Emulator aus der Host; auf iOS/Desktop `127.0.0.1`.)

## Spielablauf

`lobby → suggesting → voting → forking → suggesting …` Timer stellt der Host ein. Der Server wechselt die Phase
(pg_cron jede Minute, zusätzlich beim Aktionsaufruf und wenn ein Client den Ablauf meldet). Vorschläge sind
bis zur Abstimmung für andere unsichtbar, Stimmen bleiben geheim bis die Runde endet. Gewinnt "None of these",
wird dieselbe Position erneut diskutiert.

## Veröffentlichung

- **F-Droid:** nur Open-Source-Abhängigkeiten, keine Google-Dienste. Vor dem Release `fdroid scanner` laufen lassen.
- **App Store / Play Store:** Meldefunktion (`report_block`) und Entfernen von Nutzern (`kick_member`) sind
  bereits eingebaut. Noch nötig: Nutzungsbedingungen, Datenschutzerklärung, Konto-Löschung.

## Android-Build (Hinweis)

Gradle 8.10 läuft nicht mit JDK 25/26. Für `flutter build apk` ein JDK 17 verwenden, z. B.
`mise install java@17` und `flutter config --jdk-dir ~/.local/share/mise/installs/java/17.0.2`.
