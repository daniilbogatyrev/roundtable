\set ON_ERROR_STOP on
-- Tests für Konten (Nutzername, Löschen) und Matchmaking. Läuft nach engine_test.sql.

create or replace function pg_temp.uid(n int) returns uuid language sql as
  $$ select ('10000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create or replace function pg_temp.me(n int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', pg_temp.uid(n)::text, false); end $$;
-- Nutzer aus engine_test.sql (IDs ...00000000000n).
create or replace function pg_temp.as_user(n int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000' || n, false); end $$;
create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;
-- Alle aktuell Wartenden "altern" lassen, als hätten sie lange gewartet.
create or replace function pg_temp.age_queue() returns void language sql as
  $$ update match_queue set enqueued_at = now() - interval '1 minute' where matched_branch_id is null $$;

-- 1. Registrierung mit Nutzernamen --------------------------------------------------------
insert into auth.users (id, raw_user_meta_data)
select pg_temp.uid(n), jsonb_build_object('username', 'Player_' || n, 'terms_accepted', true)
from generate_series(1, 9) n;
select pg_temp.ok((select username from profiles where id = pg_temp.uid(1)) = 'player_1', 'username stored lowercase');
select pg_temp.ok((select display_name from profiles where id = pg_temp.uid(1)) = 'player_1', 'display name defaults to username');
select pg_temp.ok(not username_available('PLAYER_1'), 'taken username, case-insensitive');
select pg_temp.ok(not username_available('ab'), 'too short');
select pg_temp.ok(not username_available('bad name'), 'no spaces');
select pg_temp.ok(username_available('socrates'), 'free username');
do $$ begin
  insert into auth.users (id, raw_user_meta_data) values (pg_temp.uid(99), '{"username": "player_2"}');
  raise exception 'ASSERT FAILED: duplicate username must fail';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;

set role authenticated;
select pg_temp.me(1);
select update_display_name('  Plato  ');
reset role;
select pg_temp.ok((select display_name from profiles where id = pg_temp.uid(1)) = 'Plato', 'display name updated');
select pg_temp.ok((select username from profiles where id = pg_temp.uid(1)) = 'player_1', 'username unchanged');

-- 2. Rechte: interne Engine-Funktionen sind für Clients gesperrt --------------------------
set role authenticated;
do $$ begin
  perform _start_suggesting(gen_random_uuid(), true);
  raise exception 'ASSERT FAILED: internal function callable by client';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;
do $$ begin
  perform run_matchmaking();
  raise exception 'ASSERT FAILED: run_matchmaking callable by client';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;
reset role;

-- 3. Zu wenige Spieler: kein Table -------------------------------------------------------
create temp table before_tables as select id from tables;
set role authenticated;
select pg_temp.me(1); select enqueue();
select pg_temp.me(2); select enqueue();
reset role;
select pg_temp.age_queue();
select run_matchmaking();
select pg_temp.ok((select count(*) from match_queue where matched_branch_id is not null) = 0, 'two players: no match');

-- 4. Drei Spieler: noch nicht, solange niemand lange genug wartet ------------------------
update match_queue set enqueued_at = now();
set role authenticated;
select pg_temp.me(3);
select pg_temp.ok((queue_ping() ->> 'waiting')::int = 2, 'ping before enqueue sees two waiting');
select enqueue();
reset role;
select pg_temp.ok((select count(*) from match_queue where matched_branch_id is not null) = 0, 'three fresh players wait for more');

-- ... nach der Wartezeit entsteht ein Table mit allen dreien, direkt in der Vorschlagsphase.
select pg_temp.age_queue();
set role authenticated;
select pg_temp.me(3);
select pg_temp.ok((queue_ping() ->> 'matched_branch_id') is not null, 'match found after wait');
reset role;
create temp table m1 as select matched_branch_id as b from match_queue where user_id = pg_temp.uid(3);
grant select on m1 to authenticated;
select pg_temp.ok((select count(distinct matched_branch_id) from match_queue where user_id in (pg_temp.uid(1), pg_temp.uid(2), pg_temp.uid(3))) = 1, 'all three in one table');
select pg_temp.ok((select phase from branches where id = (select b from m1)) = 'suggesting', 'match table starts immediately');
select pg_temp.ok((select count(*) from branch_members where branch_id = (select b from m1)) = 3, 'three members');
select pg_temp.ok((select source from tables t join branches b on b.table_id = t.id where b.id = (select b from m1)) = 'match', 'source match');
select pg_temp.ok((select host_id is null and not is_public and question_id is not null and suggestion_secs = 180
                     from tables t join branches b on b.table_id = t.id where b.id = (select b from m1)), 'match table settings');
select pg_temp.ok(active_member_count((select b from m1)) = 3, 'all members may act in round 1');

-- Matchspieler können sofort einen Vorschlag einreichen.
set role authenticated;
select pg_temp.me(2);
select submit_block((select b from m1), 'A first thought');
reset role;

-- 5. Sieben Spieler: ein Table zu sechst, einer wartet weiter -----------------------------
set role authenticated;
select pg_temp.me(1); select enqueue();
select pg_temp.me(2); select enqueue();
select pg_temp.me(3); select enqueue();
select pg_temp.me(4); select enqueue();
select pg_temp.me(5); select enqueue();
select pg_temp.me(6); select enqueue();
reset role;
select pg_temp.ok((select count(*) from match_queue where matched_branch_id is not null) = 6, 'six players matched without waiting');
select pg_temp.ok((select count(distinct matched_branch_id) from match_queue) = 1, 'into one table');
create temp table m2 as select matched_branch_id as b from match_queue where user_id = pg_temp.uid(1);
grant select on m2 to authenticated;
select pg_temp.ok((select count(*) from branch_members where branch_id = (select b from m2)) = 6, 'six members');
-- Fragen wiederholen sich für dieselben Spieler nicht (genug Fragen in der Bank).
select pg_temp.ok((select t1.question_id <> t2.question_id
                     from branches b1 join tables t1 on t1.id = b1.table_id,
                          branches b2 join tables t2 on t2.id = b2.table_id
                    where b1.id = (select b from m1) and b2.id = (select b from m2)), 'no repeated question');

set role authenticated;
select pg_temp.me(7); select enqueue();
reset role;
select pg_temp.ok((select matched_branch_id from match_queue where user_id = pg_temp.uid(7)) is null, 'seventh waits');

-- 6. Wer sich nicht mehr meldet, wird nicht gelost ---------------------------------------
set role authenticated;
select pg_temp.me(8); select enqueue();
select pg_temp.me(9); select enqueue();
reset role;
update match_queue set last_seen = now() - interval '1 minute' where user_id = pg_temp.uid(9);
select pg_temp.age_queue();
select run_matchmaking();
select pg_temp.ok((select matched_branch_id from match_queue where user_id = pg_temp.uid(7)) is null, 'stale player not counted');
set role authenticated;
select pg_temp.me(9);
select pg_temp.ok((queue_ping() ->> 'matched_branch_id') is not null, 'returning player completes the match');
reset role;

-- leave_queue
set role authenticated;
select pg_temp.me(4); select enqueue(); select leave_queue();
select pg_temp.ok(not (queue_ping() ->> 'queued')::boolean, 'left the queue');
reset role;

-- 7. Konto löschen: Profil weg, Blöcke bleiben anonym, Tables des Hosts bleiben ----------
select pg_temp.as_user(1);  -- Host des Tables aus engine_test.sql
create temp table host_tables as select id from tables where host_id = '00000000-0000-0000-0000-000000000001';
grant select on host_tables to authenticated;
set role authenticated;
select pg_temp.me(2);
select delete_my_account();
select pg_temp.as_user(1);
select delete_my_account();
reset role;
select pg_temp.ok(not exists (select 1 from profiles where id = pg_temp.uid(2)), 'profile deleted');
select pg_temp.ok(not exists (select 1 from auth.users where id = pg_temp.uid(2)), 'auth user deleted');
select pg_temp.ok((select author_id from blocks where body = 'A first thought') is null, 'block kept without author');
select pg_temp.ok((select count(*) from tables where id in (select id from host_tables)) = (select count(*) from host_tables)
                  and (select count(*) from host_tables) > 0, 'host''s tables survive');
select pg_temp.ok((select count(*) from blocks where body = 'Pineal gland') = 1, 'other players'' blocks survive');

\echo ALL MATCHMAKING TESTS PASSED
