-- Server-Bots: Wer allein (oder zu zweit) wartet, bekommt nach bot_wait_secs Bots an den Tisch,
-- bis bot_fill_to Spieler zusammen sind. Die Bots sind als solche erkennbar ("Hypatia · Bot")
-- und handeln über die normalen RPCs (submit_block, cast_vote, join_fork), damit für sie
-- dieselben Regeln gelten wie für Menschen. Gesteuert von pg_cron, kein eigener Server nötig.

-- ---------------------------------------------------------------- Bot-Konten

alter table profiles add column is_bot boolean not null default false;
-- Zeitstempel für Stimmen, um menschliche Aktivität an einem Tisch zu erkennen (Stopp-Regel).
alter table votes add column created_at timestamptz not null default now();

-- Ohne Passwort und mit nicht zustellbarer Adresse: Niemand kann sich als Bot anmelden.
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, raw_app_meta_data,
                        raw_user_meta_data, created_at, updated_at, confirmation_token,
                        recovery_token, email_change_token_new, email_change)
select ('b0700000-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid,
       '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
       'bot-' || name || '@roundtable.invalid', '',
       '{"provider": "bot", "providers": ["bot"]}',
       jsonb_build_object('username', 'bot_' || name,
                          'display_name', initcap(name) || ' · Bot',
                          'terms_accepted', 'true'),
       now(), now(), '', '', '', ''
from unnest(array['diogenes', 'hypatia', 'zeno', 'epictetus', 'seneca', 'anaxagoras',
                  'parmenides', 'heraclitus', 'boethius', 'avicenna']) with ordinality as n(name, i)
on conflict (id) do nothing;

update profiles set is_bot = true where id::text like 'b0700000-0000-4000-8000-%';

-- ---------------------------------------------------------------- Einstellungen

insert into app_settings (key, value) values
  ('bots_enabled', 'true'),   -- Hauptschalter
  ('bot_wait_secs', '30'),    -- so lange wartet ein einzelner Spieler, bevor Bots kommen
  ('bot_fill_to', '4')        -- auf so viele Spieler wird aufgefüllt
on conflict (key) do nothing;

create function _bot_config(out enabled boolean, out wait_secs int, out fill_to int)
language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true' from app_settings where key = 'bots_enabled'), false),
         coalesce((select value::int from app_settings where key = 'bot_wait_secs'), 30),
         coalesce((select value::int from app_settings where key = 'bot_fill_to'), 4);
$$;

-- Texte der Bots (aus tools/bots.mjs).
create function _bot_thoughts() returns text[] language sql immutable as $$
  select array[
    'Before we answer, we should agree on what the key word in the question means.',
    'Our intuitions here may be shaped more by habit than by reason.',
    'Perhaps both sides are right about different things, and the conflict is only apparent.',
    'Consider the extreme case: if the claim fails there, it fails in general.',
    'What would change in practice if we accepted this? That tells us what is at stake.',
    'We keep assuming a single answer; maybe the question has several layers.',
    'The burden of proof lies with whoever claims something beyond ordinary experience.',
    'A good answer should explain why so many people believe the opposite.',
    'Let us separate what is true from what is useful to believe.',
    'The previous step is right, but it leaves out the perspective of those affected.'
  ];
$$;

-- Stabile Pseudo-Zufallszahl 0..n-1 pro Bot, Branch, Runde und Zweck.
create function _bot_roll(p_bot uuid, p_branch uuid, p_round int, p_what text, p_n int)
returns int language sql immutable as $$
  select abs(hashtext(p_bot::text || p_branch::text || p_round || p_what)) % p_n;
$$;

-- ---------------------------------------------------------------- Matchmaking mit Bots

create or replace function run_matchmaking() returns int
language plpgsql security definer set search_path = public as $$
declare
  c      record;
  bc     record;
  r      record;
  ids    uuid[];
  n      int;
  oldest timestamptz;
  real_n int;
  real_oldest timestamptz;
  q      questions;
  t_id   uuid;
  b_id   uuid;
  made   int := 0;
begin
  perform _lock_queue();
  select * into c from _match_config();
  select * into bc from _bot_config();

  delete from match_queue where matched_branch_id is not null and matched_at < now() - interval '1 hour';
  delete from match_queue where matched_branch_id is null and last_seen < now() - interval '10 minutes';
  delete from match_queue mq using profiles p where p.id = mq.user_id and p.banned_at is not null;

  -- Zu wenige echte Spieler und der älteste wartet schon lange genug: Bots dazusetzen.
  if bc.enabled then
    select count(*), min(mq.enqueued_at) into real_n, real_oldest
      from match_queue mq join profiles p on p.id = mq.user_id
     where mq.matched_branch_id is null and not p.is_bot
       and mq.last_seen > now() - make_interval(secs => c.stale_secs);
    if real_n between 1 and c.min_players - 1
       and real_oldest <= now() - make_interval(secs => bc.wait_secs) then
      insert into match_queue (user_id, enqueued_at, last_seen)
      select p.id, real_oldest, now()
        from profiles p
       where p.is_bot and p.banned_at is null
         -- keinen Bot, den ein wartender Spieler blockiert hat (oder umgekehrt)
         and not exists (
           select 1 from match_queue w join user_blocks ub
             on (ub.blocker_id = w.user_id and ub.blocked_id = p.id)
             or (ub.blocked_id = w.user_id and ub.blocker_id = p.id)
            where w.matched_branch_id is null)
       order by random()
       limit greatest(least(bc.fill_to, c.max_players), c.min_players) - real_n
      on conflict (user_id) do update
        set enqueued_at = excluded.enqueued_at, last_seen = now(),
            matched_branch_id = null, matched_at = null;
    end if;
  end if;

  loop
    ids := '{}';
    oldest := null;
    for r in
      select user_id, enqueued_at from match_queue
       where matched_branch_id is null
         and last_seen > now() - make_interval(secs => c.stale_secs)
       order by enqueued_at
    loop
      continue when exists (
        select 1 from user_blocks ub
         where (ub.blocker_id = r.user_id and ub.blocked_id = any(ids))
            or (ub.blocked_id = r.user_id and ub.blocker_id = any(ids)));
      ids := ids || r.user_id;
      oldest := coalesce(oldest, r.enqueued_at);
      exit when array_length(ids, 1) >= c.max_players;
    end loop;

    n := coalesce(array_length(ids, 1), 0);
    exit when n < c.min_players;
    exit when n < c.max_players and oldest > now() - make_interval(secs => c.wait_secs);

    -- Eine Frage, die noch keiner der (menschlichen) Spieler diskutiert hat; sonst irgendeine.
    -- Bots zählen nicht mit, sonst wären die Fragen schnell aufgebraucht.
    select qq.* into q from questions qq
     where qq.active
       and not exists (
         select 1 from tables tt
           join branches bb on bb.table_id = tt.id
           join branch_members mm on mm.branch_id = bb.id
           join profiles pp on pp.id = mm.user_id and not pp.is_bot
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

revoke execute on function run_matchmaking() from public, anon, authenticated;

-- ---------------------------------------------------------------- Bots handeln lassen

-- Stopp-Regel: Bots spielen nur, solange ein Mensch am Tisch mitmacht, also in den letzten
-- 6 Minuten (etwa eine volle Runde) etwas vorgeschlagen oder abgestimmt hat. Ein frischer Tisch
-- zählt als aktiv. So entstehen keine endlosen Tische, an denen nur Bots spielen.
create function _humans_active(p_branch uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
           select 1 from branch_members m join profiles p on p.id = m.user_id
            where m.branch_id = p_branch and not p.is_bot)
     and (
       exists (select 1 from branches b join tables t on t.id = b.table_id
                where b.id = p_branch and t.created_at > now() - interval '6 minutes')
       or exists (select 1 from branches b join blocks bl on bl.table_id = b.table_id
                    join profiles p on p.id = bl.author_id and not p.is_bot
                   where b.id = p_branch and bl.created_at > now() - interval '6 minutes')
       or exists (select 1 from branches b join branches ob on ob.table_id = b.table_id
                    join votes v on v.branch_id = ob.id
                    join profiles p on p.id = v.user_id and not p.is_bot
                   where b.id = p_branch and v.created_at > now() - interval '6 minutes'));
$$;

create function _bots_tick() returns int
language plpgsql security definer set search_path = public as $$
declare
  r      record;
  pick   uuid;
  span   numeric;
  acted  int := 0;
  thoughts text[] := _bot_thoughts();
begin
  if not (select enabled from _bot_config()) then return 0; end if;

  for r in
    select m.user_id as bot, b.id as branch, b.phase, b.round, b.phase_started_at, b.phase_ends_at
      from branch_members m
      join profiles p on p.id = m.user_id and p.is_bot
      join branches b on b.id = m.branch_id
     where b.phase in ('suggesting', 'voting', 'forking')
     order by b.id, m.user_id
  loop
    continue when not _humans_active(r.branch);
    -- Die Phase kann sich in diesem Durchlauf schon geändert haben (ein Bot hat sie beendet).
    continue when (select phase <> r.phase or round <> r.round from branches where id = r.branch);
    span := extract(epoch from r.phase_ends_at - r.phase_started_at);
    perform set_config('request.jwt.claim.sub', r.bot::text, true);

    begin
      if r.phase = 'suggesting'
         and not exists (select 1 from blocks where branch_id = r.branch and round = r.round and author_id = r.bot)
         and now() >= r.phase_started_at
                      + make_interval(secs => least(15 + _bot_roll(r.bot, r.branch, r.round, 's', 46), span / 2)) then
        perform submit_block(r.branch,
                             thoughts[1 + _bot_roll(r.bot, r.branch, r.round, 't', array_length(thoughts, 1))]);
        acted := acted + 1;

      elsif r.phase = 'voting'
         and not exists (select 1 from votes where branch_id = r.branch and round = r.round and user_id = r.bot)
         and now() >= r.phase_started_at
                      + make_interval(secs => least(8 + _bot_roll(r.bot, r.branch, r.round, 'v', 28), span / 2)) then
        -- Meist ein echter Vorschlag, selten "None of these"; nie der eigene.
        select id into pick from blocks
         where branch_id = r.branch and round = r.round and status = 'proposed'
           and author_id is distinct from r.bot
           and (is_none = (_bot_roll(r.bot, r.branch, r.round, 'n', 100) < 15)
                or not exists (select 1 from blocks x where x.branch_id = r.branch and x.round = r.round
                                 and x.status = 'proposed' and not x.is_none and x.author_id is distinct from r.bot))
         order by random() limit 1;
        if pick is not null then
          perform cast_vote(r.branch, pick);
          acted := acted + 1;
        end if;

      elsif r.phase = 'forking'
         and not exists (select 1 from fork_choices where branch_id = r.branch and round = r.round and user_id = r.bot)
         and _bot_roll(r.bot, r.branch, r.round, 'f', 100) < 30 then
        -- Einem unterlegenen Vorschlag folgen, für den der Bot gestimmt hat: So findet ein
        -- Mensch, der einen Fork will, einen zweiten Anhänger.
        select v.block_id into pick from votes v join blocks bl on bl.id = v.block_id
         where v.branch_id = r.branch and v.round = r.round and v.user_id = r.bot
           and bl.status = 'proposed' and not bl.is_none;
        if pick is not null then
          perform join_fork(r.branch, pick);
          acted := acted + 1;
        end if;
      end if;
    exception when others then
      null; -- z. B. "you can act from the next phase": im nächsten Durchlauf erneut
    end;
  end loop;

  perform set_config('request.jwt.claim.sub', '', true);
  return acted;
end $$;

revoke execute on function _bot_config(), _bot_thoughts(), _bot_roll(uuid, uuid, int, text, int),
  _humans_active(uuid), _bots_tick()
  from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('roundtable-bots', '10 seconds', 'select public._bots_tick()');
  end if;
end $$;
