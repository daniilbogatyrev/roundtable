\set ON_ERROR_STOP on
-- Zustandsbasierter Test der Phasen-Engine (Klausur Aufgabe 3).
-- Ziel 1: Übergangsüberdeckung. Jeder der 7 erlaubten Übergänge wird mindestens einmal durch
--         die echte Engine ausgelöst (nicht durch direktes UPDATE).
-- Ziel 2: Jeder geprüfte unerlaubte Übergang wird vom Trigger abgelehnt.

create or replace function pg_temp.s(n int) returns uuid language sql as
  $$ select ('50000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create or replace function pg_temp.me(n int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', pg_temp.s(n)::text, false); end $$;
create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;
create or replace function pg_temp.phase(p uuid) returns text language sql as
  $$ select phase from branches where id = p $$;
create or replace function pg_temp.expire(p uuid) returns void language sql as
  $$ update branches set phase_ends_at = now() - interval '1 second' where id = p; select tick_all(); $$;

-- Protokoll aller Übergänge, die während des Tests tatsächlich passieren.
create schema testlog;
create table testlog.transitions (from_phase text, to_phase text);
create function testlog.log() returns trigger language plpgsql security definer as $$
begin
  if new.phase is distinct from old.phase then
    insert into testlog.transitions values (old.phase, new.phase);
  end if;
  return new;
end $$;
create trigger zz_log_transition after update of phase on branches
  for each row execute function testlog.log();

insert into auth.users (id, raw_user_meta_data)
select pg_temp.s(n), jsonb_build_object('username', 'state_' || n, 'terms_accepted', true)
from generate_series(1, 8) n;
create temp table ids (k text primary key, v uuid);
create or replace function pg_temp.id(k text) returns uuid language sql as $$ select v from ids where ids.k = $1 $$;
create or replace function pg_temp.blk(br uuid, author int) returns uuid language sql as
  $$ select id from blocks where branch_id = br and author_id = pg_temp.s(author) and status = 'proposed' $$;

-- Szenario A: drei Spieler, ein Table durchläuft T1–T6 -------------------------------------------
select pg_temp.me(1);
create temp table codes as select (create_table('State machine A', '', 300, 300, 60, 3, false)).join_code as c;
select pg_temp.me(1); insert into ids select 'A', join_table((select c from codes));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'lobby', 'A starts in lobby');
select pg_temp.me(2); select join_table((select c from codes));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'lobby', 'A: lobby until min players (internal: join)');
select pg_temp.me(3); select join_table((select c from codes));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'suggesting', 'T1 lobby -> suggesting [3rd player joins]');

select pg_temp.me(1); select submit_block(pg_temp.id('A'), 'A one');
select pg_temp.me(2); select submit_block(pg_temp.id('A'), 'A two');
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'suggesting', 'A: internal transition, 2 of 3 submitted');
select pg_temp.me(3); select submit_block(pg_temp.id('A'), 'A three');
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'voting', 'T2 suggesting -> voting [all submitted]');

-- Gewinner "A one" (2 Stimmen), "A two" hat 1 Stimme: es gibt etwas zu forken.
insert into ids values ('a1', pg_temp.blk(pg_temp.id('A'), 1)), ('a2', pg_temp.blk(pg_temp.id('A'), 2));
select pg_temp.me(1); select cast_vote(pg_temp.id('A'), pg_temp.id('a2'));
select pg_temp.me(2); select cast_vote(pg_temp.id('A'), pg_temp.id('a1'));
select pg_temp.me(3); select cast_vote(pg_temp.id('A'), pg_temp.id('a1'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'forking', 'T3 voting -> forking [winner, losers with votes]');

-- Niemand forkt (ein einzelner Anhänger reicht nicht), alle bleiben.
select pg_temp.expire(pg_temp.id('A'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'suggesting', 'T4 forking -> suggesting [timer, members left]');
select pg_temp.ok((select round from branches where id = pg_temp.id('A')) = 2, 'A: round 2');

-- Runde 2: ein Vorschlag, aber keine Stimmen -> kein Konsens -> neue Runde.
-- voting -> suggesting hat zwei Wächter; beide werden einzeln geprüft.
-- Runde 2: ein Vorschlag bekommt eine Stimme, sonst nichts -> Gewinner ohne Fork.
select pg_temp.me(1); select submit_block(pg_temp.id('A'), 'A round two');
select pg_temp.expire(pg_temp.id('A'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'voting', 'T2 again [timer with a proposal]');
select pg_temp.me(2); select cast_vote(pg_temp.id('A'), (select id from blocks where body = 'A round two'));
select pg_temp.expire(pg_temp.id('A'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'suggesting', 'T5a voting -> suggesting [winner, nothing to fork]');
select pg_temp.ok((select head_block_id from branches where id = pg_temp.id('A'))
                  = (select id from blocks where body = 'A round two'), 'T5a: the winner becomes the new head');

-- Runde 3: ein Vorschlag, aber keine Stimmen -> kein Konsens, Position bleibt.
select pg_temp.me(1); select submit_block(pg_temp.id('A'), 'A round three');
select pg_temp.expire(pg_temp.id('A'));
select pg_temp.expire(pg_temp.id('A'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'suggesting', 'T5b voting -> suggesting [no consensus]');
select pg_temp.ok((select head_block_id from branches where id = pg_temp.id('A'))
                  = (select id from blocks where body = 'A round two'), 'T5b: head unchanged');
select pg_temp.ok((select status from blocks where body = 'A round three') = 'dropped', 'T5b: proposal dropped');

-- Runde 4: niemand schlägt etwas vor -> Table endet.
select pg_temp.expire(pg_temp.id('A'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'closed', 'T6 suggesting -> closed [timer, no proposals]');

-- Szenario B: vier Spieler, alle verlassen den Haupt-Branch -> T7 ---------------------------------
select pg_temp.me(4);
create temp table codes_b as select (create_table('State machine B', '', 300, 300, 60, 4, false)).join_code as c;
select pg_temp.me(4); insert into ids select 'B', join_table((select c from codes_b));
select pg_temp.me(5); select join_table((select c from codes_b));
select pg_temp.me(6); select join_table((select c from codes_b));
select pg_temp.me(7); select join_table((select c from codes_b));
select pg_temp.me(4); select submit_block(pg_temp.id('B'), 'B four');
select pg_temp.me(5); select submit_block(pg_temp.id('B'), 'B five');
select pg_temp.me(6); select submit_block(pg_temp.id('B'), 'B six');
select pg_temp.me(7); select submit_block(pg_temp.id('B'), 'B seven');
insert into ids values ('b4', pg_temp.blk(pg_temp.id('B'), 4)), ('b5', pg_temp.blk(pg_temp.id('B'), 5));
-- 2:2, der frühere Vorschlag "B four" gewinnt; u4 und u7 haben für "B five" gestimmt.
select pg_temp.me(4); select cast_vote(pg_temp.id('B'), pg_temp.id('b5'));
select pg_temp.me(7); select cast_vote(pg_temp.id('B'), pg_temp.id('b5'));
select pg_temp.me(5); select cast_vote(pg_temp.id('B'), pg_temp.id('b4'));
select pg_temp.me(6); select cast_vote(pg_temp.id('B'), pg_temp.id('b4'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('B')) = 'forking', 'B: forking');
select pg_temp.me(4); select join_fork(pg_temp.id('B'), pg_temp.id('b5'));
select pg_temp.me(7); select join_fork(pg_temp.id('B'), pg_temp.id('b5'));
select pg_temp.me(5); select leave_branch(pg_temp.id('B'));
select pg_temp.me(6); select leave_branch(pg_temp.id('B'));
select pg_temp.expire(pg_temp.id('B'));
select pg_temp.ok(pg_temp.phase(pg_temp.id('B')) = 'closed', 'T7 forking -> closed [everyone forked or left]');
insert into ids select 'Bfork', id from branches where origin_block_id = pg_temp.id('b5');
select pg_temp.ok(pg_temp.phase(pg_temp.id('Bfork')) = 'suggesting', 'fork branch is created in suggesting');

-- Ziel 1: Übergangsüberdeckung = 7/7 -----------------------------------------------------------
select pg_temp.ok((select count(*) from (
  values ('lobby', 'suggesting'), ('suggesting', 'voting'), ('suggesting', 'closed'),
         ('voting', 'suggesting'), ('voting', 'forking'), ('forking', 'suggesting'), ('forking', 'closed')
  except select from_phase, to_phase from testlog.transitions) missing) = 0,
  'transition coverage: every allowed transition was exercised');
\echo Transition coverage (from -> to, times):
select from_phase, to_phase, count(*) from testlog.transitions group by 1, 2 order by 1, 2;

-- Ziel 2: unerlaubte Übergänge werden abgelehnt ---------------------------------------------------
create or replace function pg_temp.rejects(sql text, label text) returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'ASSERT FAILED: % was accepted', label;
exception when others then
  if sqlerrm like 'ASSERT%' then raise; end if;
  if sqlerrm not like 'invalid%phase%' then raise exception 'ASSERT FAILED: % failed for another reason: %', label, sqlerrm; end if;
end $$;
select pg_temp.rejects(format('update branches set phase = %L where id = %L', 'suggesting', pg_temp.id('A')),
                       'closed -> suggesting (reopen a finished table)');
select pg_temp.rejects(format('update branches set phase = %L where id = %L', 'voting', pg_temp.id('A')),
                       'closed -> voting');
select pg_temp.rejects(format('update branches set phase = %L where id = %L', 'forking', pg_temp.id('Bfork')),
                       'suggesting -> forking (skip voting)');
select pg_temp.rejects(format('update branches set phase = %L where id = %L', 'lobby', pg_temp.id('Bfork')),
                       'suggesting -> lobby');
-- Eine Lobby, die nie voll wird.
select pg_temp.me(8);
create temp table codes_c as select (create_table('State machine C', '', 300, 300, 60, 5, false)).join_code as c;
select pg_temp.me(8); insert into ids select 'C', join_table((select c from codes_c));
select pg_temp.rejects(format('update branches set phase = %L where id = %L', 'voting', pg_temp.id('C')),
                       'lobby -> voting (skip suggesting)');
select pg_temp.rejects(format('update branches set phase = %L where id = %L', 'closed', pg_temp.id('C')),
                       'lobby -> closed');
select pg_temp.rejects(format('insert into branches (table_id, phase) select table_id, %L from branches where id = %L',
                              'closed', pg_temp.id('C')), 'insert directly as closed');
select pg_temp.ok(pg_temp.phase(pg_temp.id('A')) = 'closed', 'closed table stays closed');

drop trigger zz_log_transition on branches;
drop schema testlog cascade;
\echo ALL STATE TESTS PASSED
