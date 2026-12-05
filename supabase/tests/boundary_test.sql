\set ON_ERROR_STOP on
-- Grenzwertanalyse für das Matchmaking (Black-Box-Testentwurf, Klausur Aufgabe 2).
-- Eingaben: Anzahl wartender Spieler n, Wartezeit des Ältesten w, Funkstille eines Spielers s.
-- Regeln aus _match_config(): min 3, max 6, Wartezeit 20 s, stale nach 15 s.
-- Jeder Fall läuft in EINEM Funktionsaufruf, also einer Transaktion: now() ist dort konstant,
-- damit lassen sich die Grenzen auf die Sekunde genau treffen.

create or replace function pg_temp.p(n int) returns uuid language sql as
  $$ select ('40000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

insert into auth.users (id, raw_user_meta_data)
select pg_temp.p(n), jsonb_build_object('username', 'boundary_' || n, 'terms_accepted', true)
from generate_series(1, 13) n;

create or replace function pg_temp.mm_case(label text, n int, waited_secs int, silent_secs int,
                                            want_matched int, want_tables int)
returns void language plpgsql as $$
declare got_matched int; got_tables int;
begin
  delete from match_queue;
  insert into match_queue (user_id, enqueued_at, last_seen)
  select pg_temp.p(i), now() - make_interval(secs => waited_secs), now()
    from generate_series(1, n) i;
  -- Spieler 1 meldet sich seit silent_secs nicht mehr.
  update match_queue set last_seen = now() - make_interval(secs => silent_secs) where user_id = pg_temp.p(1);
  perform run_matchmaking();
  select count(*), count(distinct matched_branch_id) into got_matched, got_tables
    from match_queue where matched_branch_id is not null;
  if got_matched <> want_matched or got_tables <> want_tables then
    raise exception 'ASSERT FAILED: %: n=% w=%s s=%s -> % matched in % tables, expected % in %',
      label, n, waited_secs, silent_secs, got_matched, got_tables, want_matched, want_tables;
  end if;
  raise notice 'ok  %', label;
end $$;

set client_min_messages = notice;
--                  Fall                                     n   w   s  matched tables
select pg_temp.mm_case('ÄK1 leer',                            0, 60,  0,  0, 0);
select pg_temp.mm_case('ÄK1 Grenze n=2 (zu wenige)',          2, 60,  0,  0, 0);
select pg_temp.mm_case('ÄK2 n=3, w=19 s (noch warten)',       3, 19,  0,  0, 0);
select pg_temp.mm_case('ÄK3 n=3, w=20 s (Grenze: Tisch)',     3, 20,  0,  3, 1);
select pg_temp.mm_case('ÄK2 n=5, w=19 s (noch warten)',       5, 19,  0,  0, 0);
select pg_temp.mm_case('ÄK3 n=5, w=20 s (Tisch zu fünft)',    5, 20,  0,  5, 1);
select pg_temp.mm_case('ÄK4 n=6, w=0 s (sofort voll)',        6,  0,  0,  6, 1);
select pg_temp.mm_case('ÄK4 n=7, w=0 s (einer wartet)',       7,  0,  0,  6, 1);
select pg_temp.mm_case('ÄK4 n=9, w=0 s (Rest 3 wartet)',      9,  0,  0,  6, 1);
select pg_temp.mm_case('ÄK4 n=9, w=20 s (6 + 3)',             9, 20,  0,  9, 2);
select pg_temp.mm_case('ÄK4 n=12, w=0 s (zwei volle)',       12,  0,  0, 12, 2);
select pg_temp.mm_case('ÄK4 n=13, w=0 s (einer wartet)',     13,  0,  0, 12, 2);
select pg_temp.mm_case('stale s=14 s (zählt noch)',           3, 20, 14,  3, 1);
select pg_temp.mm_case('stale s=15 s (Grenze: zählt nicht)',  3, 20, 15,  0, 0);
select pg_temp.mm_case('stale s=15 s, 6 wartend -> 5 fehlen', 6,  0, 15,  0, 0);
select pg_temp.mm_case('stale s=15 s, 6 wartend, w=20 s',     6, 20, 15,  5, 1);

-- Nutzername: dieselben Äquivalenzklassen auf dem Server (Client: app/test/util_test.dart).
create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;
select pg_temp.ok(not username_available('ab'),          'username: 2 chars invalid');
select pg_temp.ok(username_available('abc'),             'username: 3 chars valid (lower bound)');
select pg_temp.ok(username_available(repeat('a', 20)),   'username: 20 chars valid (upper bound)');
select pg_temp.ok(not username_available(repeat('a', 21)), 'username: 21 chars invalid');
select pg_temp.ok(username_available('  Abc_9  '),       'username: spaces trimmed, case folded');
select pg_temp.ok(not username_available('a-b'),         'username: hyphen invalid');
select pg_temp.ok(not username_available('müller'),      'username: umlaut invalid');
-- Der Server entfernt nur Leerzeichen, keinen Tab: der Client muss vorher normalisieren.
select pg_temp.ok(not username_available(E'abc\t'),      'username: server keeps tabs (client normalizes)');

delete from match_queue;
\echo ALL BOUNDARY TESTS PASSED
