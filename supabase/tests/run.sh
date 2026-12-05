#!/usr/bin/env bash
# Führt Migration + Engine-Tests gegen ein Wegwerf-Postgres in Docker aus.
set -euo pipefail
cd "$(dirname "$0")"
NAME=roundtable-test-$$
docker run -d --rm --name "$NAME" -e POSTGRES_PASSWORD=pw postgres:16-alpine >/dev/null
trap 'docker stop "$NAME" >/dev/null' EXIT
until docker exec "$NAME" pg_isready -U postgres >/dev/null 2>&1; do sleep 0.5; done
sleep 1
psql() { docker exec -i "$NAME" psql -U postgres -v ON_ERROR_STOP=1 -q "$@"; }
psql < stub_auth.sql
for f in ../migrations/*.sql; do psql < "$f"; done
# Bots aus: Die übrigen Tests prüfen das Matchmaking ohne Auffüllen. bots_test.sql schaltet sie ein.
echo "update app_settings set value = 'false' where key = 'bots_enabled';" | psql
psql < engine_test.sql
psql < matchmaking_test.sql
psql < moderation_test.sql
psql < quality_test.sql
psql < boundary_test.sql
psql < state_test.sql
psql < bots_test.sql
