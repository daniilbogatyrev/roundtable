\set ON_ERROR_STOP on
-- Tests für Nutzungsbedingungen, Bann, Blockieren, Moderation, Wortfilter und App-Einstellungen.

create or replace function pg_temp.uid(n int) returns uuid language sql as
  $$ select ('20000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create or replace function pg_temp.me(n int) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', pg_temp.uid(n)::text, false); end $$;
create or replace function pg_temp.ok(cond boolean, msg text) returns void language plpgsql as $$
begin if not coalesce(cond, false) then raise exception 'ASSERT FAILED: %', msg; end if; end $$;
create or replace function pg_temp.fails(sql text, msg text) returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'ASSERT FAILED: %', msg;
exception when others then if sqlerrm like 'ASSERT%' then raise; end if;
end $$;
create temp table ctx (k text primary key, v text);
grant all on ctx to authenticated;

-- 1. Nutzungsbedingungen ------------------------------------------------------------------
insert into auth.users (id, raw_user_meta_data)
select pg_temp.uid(n), jsonb_build_object('username', 'mod_' || n, 'terms_accepted', true)
from generate_series(1, 6) n;
insert into auth.users (id, raw_user_meta_data) values (pg_temp.uid(9), '{"username": "no_terms"}');
select pg_temp.ok((select terms_accepted_at is not null from profiles where id = pg_temp.uid(1)), 'terms stored at sign-up');
select pg_temp.ok((select terms_accepted_at is null from profiles where id = pg_temp.uid(9)), 'no terms without consent');

set role authenticated;
select pg_temp.me(9);
select pg_temp.fails($$ select enqueue() $$, 'cannot play without accepting terms');
select accept_terms();
select enqueue();
select leave_queue();
reset role;

-- 2. Spielaufbau: Table mit 1, 2, 3; Vorschläge; Abstimmung ---------------------------------
set role authenticated;
select pg_temp.me(1);
insert into ctx select 'code', (create_table('Is courage a virtue?', '', 300, 600, 60, 3, true)).join_code;
insert into ctx select 'branch', join_table((select v from ctx where k = 'code'))::text;
select pg_temp.me(2); select join_table((select v from ctx where k = 'code'));
select pg_temp.me(3); select join_table((select v from ctx where k = 'code'));
select pg_temp.me(1); select submit_block((select v from ctx where k = 'branch')::uuid, 'Courage needs wisdom');
select pg_temp.me(2); select submit_block((select v from ctx where k = 'branch')::uuid, 'Something offensive');
reset role;

-- 3. Blockieren ---------------------------------------------------------------------------
insert into ctx select 'bad', id::text from blocks where body = 'Something offensive';
set role authenticated;
select pg_temp.me(1);
select block_author((select v from ctx where k = 'bad')::uuid);
select pg_temp.ok((select count(*) from user_blocks) = 1, 'own block visible');
select pg_temp.ok((select blocked_id from user_blocks) = pg_temp.uid(2), 'author of the block is blocked');
reset role;

-- Blockierte Paare landen nicht am selben Table.
set role authenticated;
select pg_temp.me(1); select enqueue();
select pg_temp.me(2); select enqueue();
select pg_temp.me(3); select enqueue();
select pg_temp.me(4); select enqueue();
reset role;
update match_queue set enqueued_at = now() - interval '1 minute';
select run_matchmaking();
select pg_temp.ok((select matched_branch_id from match_queue where user_id = pg_temp.uid(2)) is null,
                  'blocked player waits instead of joining the blocker');
select pg_temp.ok((select count(distinct matched_branch_id) from match_queue
                    where user_id in (pg_temp.uid(1), pg_temp.uid(3), pg_temp.uid(4))) = 1
                  and (select count(*) from match_queue where matched_branch_id is not null
                    and user_id in (pg_temp.uid(1), pg_temp.uid(3), pg_temp.uid(4))) = 3, 'others matched together (1, 3, 4)');

set role authenticated;
select pg_temp.me(1);
select unblock_user(pg_temp.uid(2));
select pg_temp.ok((select count(*) from user_blocks) = 0, 'unblocked');
reset role;

-- 4. Moderation ---------------------------------------------------------------------------
set role authenticated;
select pg_temp.me(3);
select report_block((select v from ctx where k = 'bad')::uuid, 'insulting');
select pg_temp.me(1);
select report_block((select v from ctx where k = 'bad')::uuid, 'rude');
select pg_temp.fails($$ select * from moderation_queue() $$, 'non-admin cannot read the queue');
select pg_temp.fails($$ select moderate((select v from ctx where k = 'bad')::uuid, 'remove') $$, 'non-admin cannot moderate');
reset role;

update profiles set is_admin = true where id = pg_temp.uid(5);
set role authenticated;
select pg_temp.me(5);
select pg_temp.ok((select reports from moderation_queue() where block_id = (select v from ctx where k = 'bad')::uuid) = 2,
                  'two reports grouped');
select moderate((select v from ctx where k = 'bad')::uuid, 'ban');
select pg_temp.ok(not exists (select 1 from moderation_queue()), 'queue empty after action');
reset role;
select pg_temp.ok((select body from blocks where id = (select v from ctx where k = 'bad')::uuid) = '[removed by a moderator]', 'text removed');
select pg_temp.ok((select original_body from moderation_log) = 'Something offensive', 'original kept in log');
select pg_temp.ok((select banned_at is not null from profiles where id = pg_temp.uid(2)), 'author banned');
select pg_temp.ok(not exists (select 1 from match_queue where user_id = pg_temp.uid(2)), 'banned user left the queue');

set role authenticated;
select pg_temp.me(2);
select pg_temp.fails($$ select enqueue() $$, 'banned user cannot play');
select pg_temp.fails($$ select create_table('Another question', '', 300, 600, 60, 3, false) $$, 'banned user cannot open tables');
select pg_temp.me(5);
select unban_user(pg_temp.uid(2));
select pg_temp.me(2);
select enqueue();
select leave_queue();
reset role;

-- 5. Wortfilter ---------------------------------------------------------------------------
insert into blocked_words values ('badword');
set role authenticated;
select pg_temp.me(3);
select pg_temp.fails($$ select create_table('What about BadWord here?', '', 300, 600, 60, 3, false) $$, 'filtered word in title');
select create_table('Is a badwordy word fine?', '', 300, 600, 60, 3, false);  -- nur ganze Wörter
reset role;

-- 6. App-Einstellungen --------------------------------------------------------------------
set role anon;
select pg_temp.ok((client_config() ->> 'min_build')::int = 1, 'min build readable without login');
reset role;

-- 7. Konto löschen geht auch gesperrt -----------------------------------------------------
update profiles set banned_at = now() where id = pg_temp.uid(6);
set role authenticated;
select pg_temp.me(6);
select delete_my_account();
reset role;
select pg_temp.ok(not exists (select 1 from profiles where id = pg_temp.uid(6)), 'banned user could delete account');

\echo ALL MODERATION TESTS PASSED
