\set ON_ERROR_STOP on
grant all on all tables in schema public to authenticated;

create function pg_temp.as_user(n int) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', (select ('00000000-0000-0000-0000-00000000000' || n)::text), false);
end $$;

create function pg_temp.assert(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;

-- fünf Nutzer
insert into auth.users (id, raw_user_meta_data)
select ('00000000-0000-0000-0000-00000000000' || n)::uuid, jsonb_build_object('display_name', 'U' || n, 'terms_accepted', true)
from generate_series(1, 5) n;

-- Hilfstabelle zum Merken von IDs
create temp table ctx (k text primary key, v text);
grant all on ctx to authenticated;

-- 1. Table anlegen und beitreten --------------------------------------------------------
select pg_temp.as_user(1);
insert into ctx select 'code', (create_table('Mind-Body problem', '', 300, 600, 60, 4, true)).join_code;
select pg_temp.as_user(2); insert into ctx select 'branch', join_table((select v from ctx where k='code'))::text;
select pg_temp.as_user(3); select join_table((select v from ctx where k='code'));
select pg_temp.assert((select phase from branches) = 'lobby', 'lobby until min players');
select pg_temp.as_user(4); select join_table((select v from ctx where k='code'));
select pg_temp.assert((select phase from branches) = 'suggesting', 'auto start at min players');

-- 2. Nachrücker darf in der laufenden Phase nicht handeln -------------------------------
select pg_temp.as_user(5);
select join_table((select v from ctx where k='code'));
do $$ begin
  perform submit_block((select v from ctx where k='branch')::uuid, 'late');
  raise exception 'ASSERT FAILED: latecomer must not act';
exception when others then
  if sqlerrm like 'ASSERT%' then raise; end if;
end $$;

-- 3. Vorschläge; Sichtbarkeit während der Vorschlagsphase ------------------------------
select pg_temp.as_user(1); select submit_block((select v from ctx where k='branch')::uuid, 'Soul and body are one');
select pg_temp.as_user(2); select submit_block((select v from ctx where k='branch')::uuid, 'Pineal gland');
select pg_temp.as_user(3); select submit_block((select v from ctx where k='branch')::uuid, 'Parallelism');
set role authenticated;
select pg_temp.as_user(2);
select pg_temp.assert((select count(*) from blocks) = 1, 'only own proposal visible during suggesting');
reset role;
select pg_temp.as_user(4); select submit_block((select v from ctx where k='branch')::uuid, 'Occasionalism');
select pg_temp.assert((select phase from branches) = 'voting', 'early end when all active submitted');
select pg_temp.assert((select count(*) from blocks where is_none) = 1, 'none block created');

-- 4. Abstimmen: u2,u4 -> Block von u3; u1,u3 -> Block von u2 -------------------------------
create function pg_temp.blk(n int) returns uuid language sql as
  $$ select id from blocks where author_id = ('00000000-0000-0000-0000-00000000000' || n)::uuid and round = 1 $$;
select pg_temp.as_user(2); select cast_vote((select v from ctx where k='branch')::uuid, pg_temp.blk(3));
select pg_temp.as_user(4); select cast_vote((select v from ctx where k='branch')::uuid, pg_temp.blk(3));
select pg_temp.as_user(1); select cast_vote((select v from ctx where k='branch')::uuid, pg_temp.blk(2));
do $$ begin
  perform cast_vote((select v from ctx where k='branch')::uuid, pg_temp.blk(1));
  raise exception 'ASSERT FAILED: no self vote';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;
select pg_temp.as_user(3); select cast_vote((select v from ctx where k='branch')::uuid, pg_temp.blk(2));
select pg_temp.assert((select phase from branches) = 'voting', 'latecomer u5 is active in voting, still waiting');
select pg_temp.as_user(5); select cast_vote((select v from ctx where k='branch')::uuid, pg_temp.blk(1));
select pg_temp.assert((select phase from branches) = 'forking', 'forking phase after all voted');
-- Gleichstand 2:2 -> früherer Vorschlag (u2) gewinnt
select pg_temp.assert((select status from blocks where id = pg_temp.blk(2)) = 'winner', 'u2 wins tie by earlier proposal');
select pg_temp.assert((select votes_count from blocks where id = pg_temp.blk(3)) = 2, 'vote counts revealed');

-- 5. Fork: u2 und u4 folgen dem unterlegenen Block von u3 -------------------------------
select pg_temp.as_user(2); select join_fork((select v from ctx where k='branch')::uuid, pg_temp.blk(3));
select pg_temp.as_user(4); select join_fork((select v from ctx where k='branch')::uuid, pg_temp.blk(3));
do $$ begin
  perform join_fork((select v from ctx where k='branch')::uuid, pg_temp.blk(1));
  raise exception 'ASSERT FAILED: u4 did not vote for blk1';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;
update branches set phase_ends_at = now() - interval '1 second';
select advance_branch((select v from ctx where k='branch')::uuid);
select pg_temp.assert((select count(*) from branches) = 2, 'fork branch created');
select pg_temp.assert((select count(*) from branch_members where branch_id = (select v from ctx where k='branch')::uuid) = 3, 'u2,u4 left main');
select pg_temp.assert((select phase from branches where id = (select v from ctx where k='branch')::uuid) = 'suggesting', 'main continues');
select pg_temp.assert((select round from branches where id = (select v from ctx where k='branch')::uuid) = 2, 'round 2');
select pg_temp.assert((select count(*) from blocks where status='dropped') = 3, 'u1, u4 and none dropped');

set role authenticated;
select pg_temp.as_user(1);
select pg_temp.assert((select count(*) from get_chain((select v from ctx where k='branch')::uuid)) = 1, 'main chain has 1 block');
select pg_temp.assert((select body from get_chain((select v from ctx where k='branch')::uuid)) = 'Pineal gland', 'main chain head');
reset role;
select pg_temp.assert((select body from get_chain((select id from branches where origin_block_id is not null))) = 'Parallelism', 'fork chain head');

-- 6. Runde 2: nur Timer, "None of these" gewinnt -> Wiederholung ---------------------------
select pg_temp.as_user(1); select submit_block((select v from ctx where k='branch')::uuid, 'Second block');
update branches set phase_ends_at = now() - interval '1 second' where id = (select v from ctx where k='branch')::uuid;
select tick_all();
select pg_temp.assert((select phase from branches where id = (select v from ctx where k='branch')::uuid) = 'voting', 'cron moved to voting');
select pg_temp.as_user(3);
select cast_vote((select v from ctx where k='branch')::uuid, (select id from blocks where is_none and round = 2 and branch_id = (select v from ctx where k='branch')::uuid));
update branches set phase_ends_at = now() - interval '1 second' where id = (select v from ctx where k='branch')::uuid;
select tick_all();
select pg_temp.assert((select round from branches where id = (select v from ctx where k='branch')::uuid) = 3, 'none won -> new round');
select pg_temp.assert((select status from blocks where body = 'Second block') = 'dropped', 'rejected block dropped');
select pg_temp.assert((select head_block_id from branches where id = (select v from ctx where k='branch')::uuid) = pg_temp.blk(2), 'head unchanged');

-- 7. Leere Vorschlagsphase schließt den Branch ------------------------------------------
update branches set phase_ends_at = now() - interval '1 second' where id = (select v from ctx where k='branch')::uuid;
select tick_all();
select pg_temp.assert((select phase from branches where id = (select v from ctx where k='branch')::uuid) = 'closed', 'closed when nobody suggests');

-- 8. Moderation ---------------------------------------------------------------------------
select pg_temp.as_user(1);
select report_block(pg_temp.blk(2), 'spam');
select pg_temp.assert((select count(*) from reports) = 1, 'report stored');
select kick_member((select id from branches where origin_block_id is not null), '00000000-0000-0000-0000-000000000004');
do $$ begin
  perform join_table((select v from ctx where k='code'));  -- u1 is host of other branch? host already member -> fine
exception when others then null; end $$;
select pg_temp.as_user(4);
do $$ begin
  perform join_table((select v from ctx where k='code'));
  raise exception 'ASSERT FAILED: banned user must not rejoin';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;

-- 9. Baumansicht: get_table_tree -------------------------------------------------------------
set role authenticated;
-- u2 ist dem Fork gefolgt und kein Mitglied des Haupt-Branches mehr, sieht aber dessen Geschichte.
select pg_temp.as_user(2);
select pg_temp.assert((select count(*) from get_table_tree((select table_id from branches limit 1))
                        where body in ('Soul and body are one', 'Occasionalism', 'Second block')) = 3,
                      'forked user sees dropped blocks of main branch');
select pg_temp.assert((select count(*) from blocks where body = 'Occasionalism') = 0,
                      'plain RLS still hides them');
select pg_temp.assert(not exists (select 1 from get_table_tree((select table_id from branches limit 1))
                                   where body = 'None of these'), 'none blocks are omitted');
select pg_temp.assert((select display_name from get_table_tree((select table_id from branches limit 1))
                        where body = 'Pineal gland') = 'U2', 'author names included');
reset role;

-- Privater Table: Nicht-Mitglieder bekommen nichts; laufende Vorschläge bleiben verborgen.
select pg_temp.as_user(1);
insert into ctx select 'pcode', (create_table('Free will', '', 300, 600, 60, 2, false)).join_code;
insert into ctx select 'ptable', id::text from tables where join_code = (select v from ctx where k='pcode');
select pg_temp.as_user(2); insert into ctx select 'pbranch', join_table((select v from ctx where k='pcode'))::text;
select pg_temp.as_user(3); select join_table((select v from ctx where k='pcode'));
select pg_temp.as_user(1); select submit_block((select v from ctx where k='pbranch')::uuid, 'Compatibilism');
set role authenticated;
select pg_temp.as_user(2);
select pg_temp.assert((select count(*) from get_table_tree((select v from ctx where k='ptable')::uuid)) = 0,
                      'proposals hidden during suggesting');
select pg_temp.as_user(1);
select pg_temp.assert((select count(*) from get_table_tree((select v from ctx where k='ptable')::uuid)) = 1,
                      'own proposal visible');
select pg_temp.as_user(5);
do $$ begin
  perform get_table_tree((select v from ctx where k='ptable')::uuid);
  raise exception 'ASSERT FAILED: non-member must not read private tree';
exception when others then if sqlerrm like 'ASSERT%' then raise; end if; end $$;
reset role;

\echo ALL TESTS PASSED
