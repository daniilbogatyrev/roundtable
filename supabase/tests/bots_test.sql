\set ON_ERROR_STOP on
-- Server-Bots (20261206000000_bots.sql): Auffüllen im Matchmaking, Verhalten, Stopp-Regel.

update app_settings set value = 'true' where key = 'bots_enabled';
delete from match_queue;

create or replace function pg_temp.h(n int) returns uuid language sql as
  $$ select ('60000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create or replace function pg_temp.bot(n int) returns uuid language sql as
  $$ select ('b0700000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create or replace function pg_temp.me(n int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', pg_temp.h(n)::text, false); end $$;
create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;
-- Spieler n wartet seit `secs` Sekunden; Matchmaking läuft in derselben Transaktion (now() konstant).
create or replace function pg_temp.wait_and_match(players int[], secs int) returns void language plpgsql as $$
begin
  insert into match_queue (user_id, enqueued_at, last_seen)
  select pg_temp.h(p), now() - make_interval(secs => secs), now() from unnest(players) p
  on conflict (user_id) do update set enqueued_at = excluded.enqueued_at, last_seen = now(),
                                      matched_branch_id = null, matched_at = null;
  perform run_matchmaking();
end $$;
create or replace function pg_temp.branch_of(n int) returns uuid language sql as
  $$ select matched_branch_id from match_queue where user_id = pg_temp.h(n) $$;
create or replace function pg_temp.bots_in(b uuid) returns int language sql as
  $$ select count(*)::int from branch_members m join profiles p on p.id = m.user_id where m.branch_id = b and p.is_bot $$;

insert into auth.users (id, raw_user_meta_data)
select pg_temp.h(n), jsonb_build_object('username', 'human_' || n, 'terms_accepted', true)
from generate_series(1, 20) n;

-- Bot-Konten ------------------------------------------------------------------------------
select pg_temp.ok((select count(*) from profiles where is_bot) = 10, 'ten bot profiles');
select pg_temp.ok((select bool_and(display_name like '% · Bot' and terms_accepted_at is not null)
                     from profiles where is_bot), 'bots are visibly marked and may play');

-- Auffüllen: Grenze 29 s / 30 s --------------------------------------------------------------
select pg_temp.wait_and_match(array[1], 29);
select pg_temp.ok(pg_temp.branch_of(1) is null, 'lone player after 29 s: no bots yet');
select pg_temp.wait_and_match(array[1], 30);
select pg_temp.ok(pg_temp.branch_of(1) is not null, 'lone player after 30 s: matched');
select pg_temp.ok((select count(*) from branch_members where branch_id = pg_temp.branch_of(1)) = 4,
                  'table filled to 4');
select pg_temp.ok(pg_temp.bots_in(pg_temp.branch_of(1)) = 3, 'three of them are bots');
select pg_temp.ok((select phase from branches where id = pg_temp.branch_of(1)) = 'suggesting', 'bot table starts');

-- Zwei Wartende: zwei Bots dazu.
select pg_temp.wait_and_match(array[2, 3], 45);
select pg_temp.ok(pg_temp.branch_of(2) = pg_temp.branch_of(3), 'two players share a table');
select pg_temp.ok(pg_temp.bots_in(pg_temp.branch_of(2)) = 2, 'two players get two bots');

-- Drei echte Spieler: normales Matchmaking, keine Bots.
select pg_temp.wait_and_match(array[4, 5, 6], 60);
select pg_temp.ok(pg_temp.bots_in(pg_temp.branch_of(4)) = 0, 'three real players: no bots');

-- Blockierte Bots werden nicht gelost: Spieler 7 blockiert 7 von 10 Bots.
insert into user_blocks (blocker_id, blocked_id) select pg_temp.h(7), pg_temp.bot(i) from generate_series(1, 7) i;
select pg_temp.wait_and_match(array[7], 30);
select pg_temp.ok((select array_agg(user_id order by user_id) from branch_members m
                    join profiles p on p.id = m.user_id and p.is_bot
                   where m.branch_id = pg_temp.branch_of(7))
                  = array[pg_temp.bot(8), pg_temp.bot(9), pg_temp.bot(10)], 'only unblocked bots join');

-- Bots ausgeschaltet: niemand wird aufgefüllt.
update app_settings set value = 'false' where key = 'bots_enabled';
select pg_temp.wait_and_match(array[8], 60);
select pg_temp.ok(pg_temp.branch_of(8) is null, 'switched off: no bots');
update app_settings set value = 'true' where key = 'bots_enabled';
delete from match_queue where user_id = pg_temp.h(8);

-- Verhalten: eine Runde mit Spieler 1 und drei Bots ----------------------------------------
create temp table bb as select pg_temp.branch_of(1) as b;
grant select on bb to authenticated;
-- Alle sollen sofort handeln dürfen, auch wenn wir die Phase gleich in die Vergangenheit legen.
update branch_members set joined_at = now() - interval '1 hour' where branch_id = (select b from bb);

select pg_temp.ok(_bots_tick() = 0, 'bots wait at least 15 s before proposing');
update branches set phase_started_at = now() - interval '61 seconds' where id = (select b from bb);
select _bots_tick();
select pg_temp.ok((select count(*) from blocks bl join profiles p on p.id = bl.author_id and p.is_bot
                    where bl.branch_id = (select b from bb) and bl.round = 1) = 3, 'all three bots proposed');
select pg_temp.ok((select phase from branches where id = (select b from bb)) = 'suggesting',
                  'phase waits for the human');
select pg_temp.me(1);
select submit_block((select b from bb), 'A human thought about harm and character.');
select pg_temp.ok((select phase from branches where id = (select b from bb)) = 'voting', 'human completes the proposals');

select pg_temp.ok(_bots_tick() = 0, 'bots wait at least 8 s before voting');
update branches set phase_started_at = now() - interval '36 seconds' where id = (select b from bb);
select _bots_tick();
select pg_temp.ok((select count(*) from votes v join profiles p on p.id = v.user_id and p.is_bot
                    where v.branch_id = (select b from bb) and v.round = 1) = 3, 'all three bots voted');
select pg_temp.ok(not exists (select 1 from votes v join blocks bl on bl.id = v.block_id
                               where v.branch_id = (select b from bb) and bl.author_id = v.user_id),
                  'no bot voted for itself');
select pg_temp.me(1);
select cast_vote((select b from bb),
                 (select id from blocks where branch_id = (select b from bb) and round = 1
                     and author_id <> pg_temp.h(1) and not is_none limit 1));
-- Fork-Phase (falls es eine gibt) per Timer beenden.
update branches set phase_ends_at = now() - interval '1 second' where id = (select b from bb) and phase = 'forking';
select tick_all();
select pg_temp.ok((select phase = 'suggesting' and round = 2 from branches where id = (select b from bb)),
                  'one human and three bots reach round 2');

-- Stopp-Regel: Der Mensch war seit über 6 Minuten nicht aktiv -> Bots schweigen, Tisch endet.
update tables set created_at = now() - interval '1 hour' where id = (select table_id from branches where id = (select b from bb));
update blocks set created_at = now() - interval '1 hour' where table_id = (select table_id from branches where id = (select b from bb));
update votes set created_at = now() - interval '1 hour' where branch_id = (select b from bb);
update branches set phase_started_at = now() - interval '2 minutes' where id = (select b from bb);
select pg_temp.ok(_bots_tick() = 0 or not exists (
                    select 1 from blocks where branch_id = (select b from bb) and round = 2),
                  'inactive human: bots stay silent');
select pg_temp.ok(not exists (select 1 from blocks where branch_id = (select b from bb) and round = 2),
                  'no bot proposals in round 2');
update branches set phase_ends_at = now() - interval '1 second' where id = (select b from bb);
select tick_all();
select pg_temp.ok((select phase from branches where id = (select b from bb)) = 'closed',
                  'table closes instead of running forever with bots');

-- Fragenwahl ignoriert, was Bots schon diskutiert haben --------------------------------------
-- Nur zwei Fragen aktiv. Q1 haben alle Bots gespielt, Q2 der Mensch. Richtig ist immer Q1;
-- würden Bots mitzählen, wären beide "verbraucht" und die Wahl fiele zufällig.
create temp table qq as
  select (select id from questions where active order by id limit 1) as q1,
         (select id from questions where active order by id offset 1 limit 1) as q2;
create temp table saved_active as select id from questions where active;
update questions set active = (id in (select q1 from qq union select q2 from qq));
do $$
declare t uuid; br uuid;
begin
  insert into tables (host_id, title, join_code, question_id, source)
  values (null, 'bots played Q1', gen_join_code(), (select q1 from qq), 'match') returning id into t;
  insert into branches (table_id) values (t) returning id into br;
  insert into branch_members (branch_id, user_id) select br, id from profiles where is_bot;
  for n in 10..15 loop
    insert into tables (host_id, title, join_code, question_id, source)
    values (null, 'human played Q2', gen_join_code(), (select q2 from qq), 'match') returning id into t;
    insert into branches (table_id) values (t) returning id into br;
    insert into branch_members (branch_id, user_id) values (br, pg_temp.h(n));
    perform pg_temp.wait_and_match(array[n], 30);
    if (select t2.question_id from branches b2 join tables t2 on t2.id = b2.table_id
         where b2.id = pg_temp.branch_of(n)) <> (select q1 from qq) then
      raise exception 'ASSERT FAILED: question choice must ignore what bots have discussed';
    end if;
  end loop;
end $$;
update questions set active = (id in (select id from saved_active));

delete from match_queue;
update app_settings set value = 'false' where key = 'bots_enabled';
\echo ALL BOT TESTS PASSED
