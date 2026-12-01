-- Matchmaking: PLAY stellt Spieler in eine Warteschlange; der Server bildet daraus Tables
-- mit einer Frage aus einer kuratierten Fragenbank.

-- ---------------------------------------------------------------- Fragenbank

create table questions (
  id         uuid primary key default gen_random_uuid(),
  text       text not null unique check (char_length(text) between 3 and 200),
  category   text not null,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

alter table questions enable row level security;
create policy questions_read on questions for select to authenticated using (active);

insert into questions (category, text) values
  ('mind', 'Is the mind the same as the brain?'),
  ('mind', 'Could a machine ever truly understand something?'),
  ('mind', 'Do animals have a point of view?'),
  ('mind', 'Is free will compatible with a world governed by physical laws?'),
  ('mind', 'Are you the same person you were ten years ago?'),
  ('mind', 'Can we ever know what another person really feels?'),
  ('mind', 'Are emotions a kind of knowledge?'),
  ('ethics', 'Is lying ever a duty?'),
  ('ethics', 'What do we owe to strangers?'),
  ('ethics', 'Is it wrong to eat animals?'),
  ('ethics', 'Do the ends ever justify the means?'),
  ('ethics', 'Is it morally better to be kind or to be fair?'),
  ('ethics', 'Do we have duties to future generations?'),
  ('ethics', 'Can an action be wrong if nobody is harmed?'),
  ('ethics', 'Is forgiveness always a virtue?'),
  ('society', 'When is it right to break the law?'),
  ('society', 'Should everyone''s vote count the same?'),
  ('society', 'Is a perfectly equal society desirable?'),
  ('society', 'Where does free speech end?'),
  ('society', 'Do borders have moral weight?'),
  ('society', 'Is privacy a right or a privilege?'),
  ('society', 'Should we be ruled by experts?'),
  ('meaning', 'What makes a life meaningful?'),
  ('meaning', 'Is happiness the highest good?'),
  ('meaning', 'Would you want to live forever?'),
  ('meaning', 'Is it better to have loved and lost than never to have loved?'),
  ('meaning', 'Does a meaningful life require suffering?'),
  ('meaning', 'What is a good death?'),
  ('meaning', 'Is work necessary for a fulfilled life?'),
  ('knowledge', 'Can we be certain of anything?'),
  ('knowledge', 'Is science the only path to truth?'),
  ('knowledge', 'Does beauty exist outside the eye of the beholder?'),
  ('knowledge', 'Are mathematical truths discovered or invented?'),
  ('knowledge', 'Is it rational to believe in something without evidence?'),
  ('knowledge', 'Can history ever be objective?'),
  ('knowledge', 'Is common sense a reliable guide?'),
  ('technology', 'Should we fear artificial intelligence?'),
  ('technology', 'Does social media make us less free?'),
  ('technology', 'Should humans enhance themselves with technology?'),
  ('technology', 'Is a world without work a utopia or a dystopia?'),
  ('technology', 'Would a perfect simulation of you be you?'),
  ('technology', 'Who is responsible when an algorithm causes harm?');

-- Zufällige Frage, z. B. für "Surprise me" beim Eröffnen eines eigenen Tables.
create function random_question() returns text
language sql volatile security definer set search_path = public as $$
  select text from questions where active order by random() limit 1;
$$;

grant execute on function random_question() to authenticated;

-- ---------------------------------------------------------------- Tables aus dem Matchmaking

alter table tables add column question_id uuid references questions on delete set null;
alter table tables add column source text not null default 'custom' check (source in ('custom', 'match'));

-- ---------------------------------------------------------------- Warteschlange

create table match_queue (
  user_id           uuid primary key references profiles on delete cascade,
  enqueued_at       timestamptz not null default now(),
  last_seen         timestamptz not null default now(),
  matched_branch_id uuid references branches on delete set null,
  matched_at        timestamptz
);

alter table match_queue enable row level security;
create policy match_queue_read on match_queue for select to authenticated using (user_id = auth.uid());

-- Alle Stellschrauben des Matchmakings an einem Ort.
create function _match_config(
  out min_players int, out max_players int, out wait_secs int, out stale_secs int,
  out suggestion_secs int, out voting_secs int, out fork_secs int
) language sql immutable as $$
  select 3, 6, 20, 15, 180, 120, 45;
$$;

-- Alle Funktionen, die die Warteschlange anfassen, nehmen zuerst diese Sperre. Sonst hält ein
-- Ping die Zeilensperre auf seinen Eintrag, während das Matchmaking (mit der Sperre) genau
-- diesen Eintrag aktualisieren will: Deadlock.
create function _lock_queue() returns void language sql as $$
  select pg_advisory_xact_lock(hashtext('roundtable-matchmaking'));
$$;

-- Bildet aus wartenden Spielern Tables. Gezählt wird nur, wer sich in den letzten
-- stale_secs gemeldet hat (queue_ping), damit niemand mit einer geschlossenen App
-- in eine Partie gelost wird. Ein Table entsteht, sobald max_players warten oder
-- mindestens min_players da sind und der Älteste schon wait_secs gewartet hat.
create function run_matchmaking() returns int
language plpgsql security definer set search_path = public as $$
declare
  c      record;
  ids    uuid[];
  n      int;
  oldest timestamptz;
  q      questions;
  t_id   uuid;
  b_id   uuid;
  made   int := 0;
begin
  perform _lock_queue();
  select * into c from _match_config();

  delete from match_queue where matched_branch_id is not null and matched_at < now() - interval '1 hour';
  delete from match_queue where matched_branch_id is null and last_seen < now() - interval '10 minutes';

  loop
    select array_agg(s.user_id order by s.enqueued_at), min(s.enqueued_at) into ids, oldest
      from (select user_id, enqueued_at from match_queue
             where matched_branch_id is null
               and last_seen > now() - make_interval(secs => c.stale_secs)
             order by enqueued_at
             limit c.max_players) s;
    n := coalesce(array_length(ids, 1), 0);
    exit when n < c.min_players;
    exit when n < c.max_players and oldest > now() - make_interval(secs => c.wait_secs);

    -- Eine Frage, die noch keiner der Spieler diskutiert hat; sonst irgendeine.
    select qq.* into q from questions qq
     where qq.active
       and not exists (
         select 1 from tables tt
           join branches bb on bb.table_id = tt.id
           join branch_members mm on mm.branch_id = bb.id
          where tt.question_id = qq.id and mm.user_id = any(ids))
     order by random() limit 1;
    if q.id is null then
      select * into q from questions where active order by random() limit 1;
    end if;
    exit when q.id is null;

    insert into tables (host_id, title, join_code, suggestion_secs, voting_secs, fork_secs,
                        min_players, is_public, question_id, source)
    values (null, q.text, gen_join_code(), c.suggestion_secs, c.voting_secs, c.fork_secs,
            n, false, q.id, 'match')
    returning id into t_id;
    insert into branches (table_id) values (t_id) returning id into b_id;
    insert into branch_members (branch_id, user_id, joined_at)
    select b_id, u, now() - interval '1 second' from unnest(ids) u;
    perform _start_suggesting(b_id, false);

    update match_queue set matched_branch_id = b_id, matched_at = now() where user_id = any(ids);
    made := made + 1;
  end loop;

  return made;
end $$;

-- PLAY: in die Warteschlange (oder zurück an deren Ende, falls man schon drin war).
create function enqueue() returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid();
begin
  perform _lock_queue();
  insert into match_queue (user_id) values (u)
  on conflict (user_id) do update
    set enqueued_at = now(), last_seen = now(), matched_branch_id = null, matched_at = null;
  perform run_matchmaking();
end $$;

create function leave_queue() returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _lock_queue();
  delete from match_queue where user_id = _uid();
end $$;

-- Herzschlag des wartenden Clients (alle paar Sekunden): hält den Platz in der Schlange,
-- stößt das Matchmaking an und meldet, wie viele warten und ob ein Table gefunden wurde.
create function queue_ping() returns json
language plpgsql security definer set search_path = public as $$
declare
  u uuid := _uid();
  r match_queue;
  stale int := (select stale_secs from _match_config());
begin
  perform _lock_queue();
  update match_queue set last_seen = now() where user_id = u and matched_branch_id is null;
  perform run_matchmaking();
  select * into r from match_queue where user_id = u;
  return json_build_object(
    'queued', r.user_id is not null,
    'matched_branch_id', r.matched_branch_id,
    'waiting', (select count(*) from match_queue
                 where matched_branch_id is null and last_seen > now() - make_interval(secs => stale))
  );
end $$;

grant execute on function enqueue(), leave_queue(), queue_ping() to authenticated;

-- ---------------------------------------------------------------- Rechte aufräumen

-- Supabase gibt anon/authenticated standardmäßig EXECUTE auf alle Funktionen in public.
-- Interne Funktionen der Engine dürfen Clients aber nicht direkt aufrufen (sonst könnte man
-- z. B. mit _start_suggesting Runden überspringen).
revoke execute on function
  _start_suggesting(uuid, boolean), _maybe_start(uuid), gen_join_code(), handle_new_user(),
  run_matchmaking(), _match_config(), _lock_queue(), tick_all()
  from public, anon, authenticated;

-- ---------------------------------------------------------------- Zeitgeber

-- Phasenwechsel und Matchmaking alle 10 Sekunden (pg_cron >= 1.5 kann Sekunden-Intervalle).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('roundtable-tick', '10 seconds', 'select public.tick_all()');
    perform cron.schedule('roundtable-matchmaking', '10 seconds', 'select public.run_matchmaking()');
  end if;
end $$;
