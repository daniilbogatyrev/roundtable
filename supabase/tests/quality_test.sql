\set ON_ERROR_STOP on
-- Tests für die Antwortmaße der Qualitätsszenarien (ISO 25010). Läuft nach den anderen Tests.
--   QS-1 Leistungseffizienz/Zeitverhalten: Matchmaking unter Last
--   QS-2 Security/Vertraulichkeit: Stimmen bleiben geheim, RLS überall
--   QS-3 Zuverlässigkeit/Fehlertoleranz: ein Spieler schweigt, kein Table bleibt hängen

create or replace function pg_temp.q(n int) returns uuid language sql as
  $$ select ('30000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create or replace function pg_temp.me(n int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', pg_temp.q(n)::text, false); end $$;
create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;
-- Alle laufenden Phasen als abgelaufen markieren, dann einen Cron-Lauf simulieren.
create or replace function pg_temp.expire(p_branch uuid) returns void language sql as
  $$ update branches set phase_ends_at = now() - interval '1 second' where id = p_branch $$;
-- Invariante für QS-3: Nach einem Cron-Lauf gibt es keinen aktiven Branch ohne oder mit
-- abgelaufener Deadline. Sonst würde ein Table für immer warten.
create or replace function pg_temp.no_stuck_branches() returns boolean language sql as $$
  select not exists (select 1 from branches
                      where phase in ('suggesting', 'voting', 'forking')
                        and (phase_ends_at is null or phase_ends_at < now()))
$$;

-- Supabase gibt anon und authenticated standardmäßig Zugriff auf alle Tabellen; nur RLS schützt.
grant select on all tables in schema public to anon;

insert into auth.users (id, raw_user_meta_data)
select pg_temp.q(n), jsonb_build_object('username', 'quality_' || n, 'terms_accepted', true)
from generate_series(1, 63) n;
-- Reste aus den anderen Tests sollen nicht mitgelost werden.
delete from match_queue;

-- QS-2: Jede Tabelle im Schema public hat RLS ------------------------------------------------
select pg_temp.ok(not exists (select 1 from pg_class
                               where relnamespace = 'public'::regnamespace and relkind = 'r'
                                 and not relrowsecurity),
                  'QS-2: every public table has row level security: ' ||
                  coalesce((select string_agg(relname, ', ') from pg_class
                             where relnamespace = 'public'::regnamespace and relkind = 'r'
                               and not relrowsecurity), ''));

-- QS-3 Vorbereitung: Match mit drei Spielern ---------------------------------------------------
set role authenticated;
select pg_temp.me(1); select enqueue();
select pg_temp.me(2); select enqueue();
select pg_temp.me(3); select enqueue();
reset role;
update match_queue set enqueued_at = now() - interval '1 minute';
select run_matchmaking();
create temp table qb as select matched_branch_id as b from match_queue where user_id = pg_temp.q(1);
grant select on qb to authenticated, anon;
select pg_temp.ok((select b from qb) is not null, 'three players matched');

-- QS-3 (b): Spieler 3 schweigt. Die anderen reichen ein, die Phase wartet bis zum Timer.
set role authenticated;
select pg_temp.me(1); select submit_block((select b from qb), 'Quality thought one');
select pg_temp.me(2); select submit_block((select b from qb), 'Quality thought two');
reset role;
select pg_temp.ok((select phase from branches where id = (select b from qb)) = 'suggesting',
                  'QS-3: silent player keeps the phase open until the timer');
select pg_temp.ok((select phase_ends_at from branches where id = (select b from qb)) <= now() + interval '180 seconds',
                  'QS-3: suggesting phase has a deadline within 180 s');
select pg_temp.expire((select b from qb));
select tick_all();
select pg_temp.ok((select phase from branches where id = (select b from qb)) = 'voting',
                  'QS-3: timer moves the table on despite the silent player');
select pg_temp.ok(pg_temp.no_stuck_branches(), 'QS-3: no stuck branch after tick (suggesting)');

-- QS-2: geheime Abstimmung -----------------------------------------------------------------------
create or replace function pg_temp.blk(n int) returns uuid language sql as
  $$ select id from blocks where author_id = pg_temp.q(n) and branch_id = (select b from qb) $$;
set role authenticated;
select pg_temp.me(1); select cast_vote((select b from qb), pg_temp.blk(2));
-- Spieler 2 hat noch nicht abgestimmt und sieht keine einzige Stimme.
select pg_temp.me(2);
select pg_temp.ok((select count(*) from votes) = 0, 'QS-2: other players'' votes are invisible');
select pg_temp.ok((select coalesce(sum(votes_count), 0) from blocks where branch_id = (select b from qb)) = 0,
                  'QS-2: no running tally during voting');
select pg_temp.ok((select count(*) from get_table_tree((select table_id from branches where id = (select b from qb)))
                    where votes_count > 0) = 0,
                  'QS-2: tree view leaks no running tally');
select cast_vote((select b from qb), pg_temp.blk(1));
select pg_temp.ok((select count(*) from votes) = 1, 'QS-2: a player sees exactly their own vote');
select pg_temp.ok((select block_id from votes) = pg_temp.blk(1), 'QS-2: and it is the right one');
reset role;

-- Ohne Anmeldung (Anon-Key aus dem Client) gibt es gar nichts.
set role anon;
select set_config('request.jwt.claim.sub', '', false);
select pg_temp.ok((select count(*) from votes) = 0, 'QS-2: anon sees no votes');
select pg_temp.ok((select count(*) from blocks) = 0, 'QS-2: anon sees no proposals');
select pg_temp.ok((select count(*) from profiles) = 0, 'QS-2: anon sees no profiles');
select pg_temp.ok((select count(*) from match_queue) = 0, 'QS-2: anon sees no queue');
select pg_temp.ok((select count(*) from reports) = 0, 'QS-2: anon sees no reports');
do $$ begin
  perform cast_vote((select b from qb), pg_temp.blk(1));
  raise exception 'ASSERT FAILED: QS-2: anon must not vote';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;
reset role;

-- QS-3 (b) weiter: Spieler 3 stimmt nicht ab, der Timer beendet die Abstimmung.
select pg_temp.ok((select phase from branches where id = (select b from qb)) = 'voting',
                  'QS-3: voting waits for the silent player');
select pg_temp.expire((select b from qb));
select tick_all();
select pg_temp.ok((select phase from branches where id = (select b from qb)) in ('forking', 'suggesting'),
                  'QS-3: timer ends voting despite the silent player');
select pg_temp.ok(pg_temp.no_stuck_branches(), 'QS-3: no stuck branch after tick (voting)');
-- Nach der Runde sind nur die Summen sichtbar.
set role authenticated;
select pg_temp.me(3);
select pg_temp.ok((select sum(votes_count) from blocks where branch_id = (select b from qb)) = 2,
                  'QS-2: totals visible after the round');
select pg_temp.ok((select count(*) from votes) = 0, 'QS-2: individual votes stay secret after the round');
reset role;
select pg_temp.expire((select b from qb));
select tick_all();
select pg_temp.ok((select phase = 'suggesting' and round = 2 from branches where id = (select b from qb)),
                  'QS-3: next round starts on time');
select pg_temp.ok(pg_temp.no_stuck_branches(), 'QS-3: no stuck branch after tick (forking)');

-- QS-1: 60 Spieler drücken gleichzeitig PLAY ----------------------------------------------------
create temp table qs1 (max_ms numeric, total_ms numeric);
do $$
declare t0 timestamptz; t1 timestamptz; worst numeric := 0; started timestamptz := clock_timestamp();
begin
  for n in 4..63 loop
    perform pg_temp.me(n);
    t0 := clock_timestamp();
    perform enqueue();
    t1 := clock_timestamp();
    worst := greatest(worst, extract(epoch from t1 - t0) * 1000);
  end loop;
  insert into qs1 values (worst, extract(epoch from clock_timestamp() - started) * 1000);
end $$;
select pg_temp.ok((select count(*) from match_queue
                    where user_id in (select pg_temp.q(n) from generate_series(4, 63) n)
                      and matched_branch_id is null) = 0,
                  'QS-1: all 60 players matched immediately, without waiting for cron');
select pg_temp.ok((select count(distinct matched_branch_id) from match_queue
                    where user_id in (select pg_temp.q(n) from generate_series(4, 63) n)) = 10,
                  'QS-1: 60 players form 10 full tables');
select pg_temp.ok((select max_ms from qs1) < 500, 'QS-1: slowest enqueue under 500 ms');
\echo QS-1 enqueue latency (ms):
select round(max_ms, 1) as slowest_enqueue_ms, round(total_ms, 1) as all_60_ms from qs1;

-- QS-3 unter Last: ein Cron-Lauf bewegt alle abgelaufenen Tables auf einmal.
update branches set phase_ends_at = now() - interval '1 second' where phase in ('suggesting', 'voting', 'forking');
create temp table tick_ms as select clock_timestamp() as t0;
select tick_all();
select pg_temp.ok(pg_temp.no_stuck_branches(), 'QS-3: one tick handles every expired table');
select pg_temp.ok((select extract(epoch from clock_timestamp() - t0) from tick_ms) < 2,
                  'QS-3: tick over all tables well under the 10 s cron interval');

\echo ALL QUALITY TESTS PASSED
