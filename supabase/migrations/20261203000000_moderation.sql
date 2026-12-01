-- Moderation und Store-Anforderungen: Nutzungsbedingungen, Sperren (Bann), Blockieren anderer
-- Spieler, Moderations-Warteschlange, Wortfilter und eine Mindestversion für die App.

-- ---------------------------------------------------------------- Profile

alter table profiles add column is_admin boolean not null default false;
alter table profiles add column banned_at timestamptz;
alter table profiles add column terms_accepted_at timestamptz;

-- Nutzungsbedingungen werden bei der Registrierung bestätigt (Metadatum terms_accepted).
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  u text := lower(nullif(trim(new.raw_user_meta_data ->> 'username'), ''));
begin
  insert into profiles (id, username, display_name, terms_accepted_at)
  values (
    new.id,
    u,
    coalesce(nullif(left(trim(new.raw_user_meta_data ->> 'display_name'), 40), ''), u, 'Anon'),
    case when (new.raw_user_meta_data ->> 'terms_accepted') = 'true' then now() end
  );
  return new;
end $$;

-- Für Konten ohne Zustimmung (ältere oder im Dashboard angelegte): nachträglich zustimmen.
create function accept_terms() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  update profiles set terms_accepted_at = coalesce(terms_accepted_at, now()) where id = auth.uid();
end $$;

grant execute on function accept_terms() to authenticated;

-- Jede Spielaktion läuft über _uid(). Wer gesperrt ist oder den Bedingungen nicht zugestimmt
-- hat, kann nicht spielen (Lesen, Konto löschen und Zustimmen gehen weiterhin).
create or replace function _uid() returns uuid language plpgsql stable as $$
declare p profiles;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  select * into p from profiles where id = auth.uid();
  if p.banned_at is not null then raise exception 'your account has been suspended'; end if;
  if p.id is not null and p.terms_accepted_at is null then raise exception 'please accept the terms of use first'; end if;
  return auth.uid();
end $$;

-- Konto löschen muss auch gesperrten Nutzern möglich sein: eigene Prüfung statt _uid().
create or replace function delete_my_account() returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  delete from auth.users where id = auth.uid();
end $$;

-- ---------------------------------------------------------------- Blockieren

-- Blockiert den Autor eines Blocks, ohne dass der Client dessen Identität kennen muss
-- (Vorschläge erscheinen in der Abstimmung anonym).
create function block_author(p_block uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  select author_id into a from blocks where id = p_block;
  if a is null or a = auth.uid() then return; end if;
  insert into user_blocks (blocker_id, blocked_id) values (auth.uid(), a) on conflict do nothing;
end $$;

create function unblock_user(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from user_blocks where blocker_id = auth.uid() and blocked_id = p_user;
end $$;

grant execute on function block_author(uuid), unblock_user(uuid) to authenticated;

-- Matchmaking: wer sich gegenseitig (in eine Richtung reicht) blockiert hat, landet nicht am
-- selben Table. Die Gruppe wird gierig aus den am längsten Wartenden zusammengestellt.
create or replace function run_matchmaking() returns int
language plpgsql security definer set search_path = public as $$
declare
  c      record;
  r      record;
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
  delete from match_queue mq using profiles p where p.id = mq.user_id and p.banned_at is not null;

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

revoke execute on function run_matchmaking() from public, anon, authenticated;

-- ---------------------------------------------------------------- Wortfilter

-- Wörter, die in Vorschlägen und Fragen nicht vorkommen dürfen (ganze Wörter, ohne Groß-/
-- Kleinschreibung). Pflege über das Supabase-Dashboard; startet leer.
create table blocked_words (word text primary key check (word = lower(trim(word)) and word <> ''));
alter table blocked_words enable row level security;

create function _check_text(p text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if exists (
    select 1 from blocked_words
     where lower(p) ~ ('\m' || regexp_replace(word, '([.*+?^${}()|\[\]\\])', '\\\1', 'g') || '\M')
  ) then
    raise exception 'this text contains words that are not allowed here';
  end if;
end $$;

create function _blocks_text_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not new.is_none and not coalesce(current_setting('roundtable.moderating', true), '') = 'on' then
    perform _check_text(new.body);
  end if;
  return new;
end $$;

create trigger blocks_text_guard before insert or update of body on blocks
  for each row execute function _blocks_text_guard();

create function _tables_text_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform _check_text(new.title || ' ' || new.rules);
  return new;
end $$;

create trigger tables_text_guard before insert or update of title, rules on tables
  for each row execute function _tables_text_guard();

-- ---------------------------------------------------------------- Moderation

alter table reports add column resolved_at timestamptz;
alter table reports add column resolution text check (resolution in ('removed', 'banned', 'dismissed'));

-- Originaltexte entfernter Blöcke (nur für Admins über das Dashboard einsehbar).
create table moderation_log (
  id            uuid primary key default gen_random_uuid(),
  block_id      uuid references blocks on delete set null,
  author_id     uuid references profiles on delete set null,
  original_body text not null,
  action        text not null,
  admin_id      uuid references profiles on delete set null,
  created_at    timestamptz not null default now()
);
alter table moderation_log enable row level security;

create function _require_admin() returns uuid
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce((select is_admin from profiles where id = auth.uid()), false) then
    raise exception 'moderators only';
  end if;
  return auth.uid();
end $$;

-- Offene Meldungen, gruppiert nach Block.
create function moderation_queue()
returns table (block_id uuid, body text, author_id uuid, author_name text, author_banned boolean,
               table_title text, reports int, reasons text[], first_reported timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform _require_admin();
  return query
    select bl.id, bl.body, bl.author_id, p.username, p.banned_at is not null, t.title,
           count(r.id)::int, array_agg(r.reason order by r.created_at), min(r.created_at)
      from reports r
      join blocks bl on bl.id = r.block_id
      join tables t on t.id = bl.table_id
      left join profiles p on p.id = bl.author_id
     where r.resolved_at is null
     group by bl.id, bl.body, bl.author_id, p.username, p.banned_at, t.title
     order by min(r.created_at);
end $$;

-- Aktion zu einem gemeldeten Block: 'remove' (Text ersetzen), 'ban' (entfernen und Autor
-- sperren) oder 'dismiss' (Meldungen verwerfen).
create function moderate(p_block uuid, p_action text) returns void
language plpgsql security definer set search_path = public as $$
declare
  admin uuid := _require_admin();
  bl    blocks;
begin
  if p_action not in ('remove', 'ban', 'dismiss') then raise exception 'unknown action'; end if;
  select * into bl from blocks where id = p_block;
  if bl.id is null then raise exception 'block not found'; end if;

  if p_action in ('remove', 'ban') and bl.body <> '[removed by a moderator]' then
    insert into moderation_log (block_id, author_id, original_body, action, admin_id)
    values (bl.id, bl.author_id, bl.body, p_action, admin);
    perform set_config('roundtable.moderating', 'on', true);
    update blocks set body = '[removed by a moderator]' where id = bl.id;
    perform set_config('roundtable.moderating', 'off', true);
  end if;

  if p_action = 'ban' and bl.author_id is not null then
    update profiles set banned_at = now() where id = bl.author_id and banned_at is null;
    delete from match_queue where user_id = bl.author_id;
  end if;

  update reports
     set resolved_at = now(),
         resolution = case p_action when 'remove' then 'removed' when 'ban' then 'banned' else 'dismissed' end
   where block_id = bl.id and resolved_at is null;
end $$;

create function unban_user(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _require_admin();
  update profiles set banned_at = null where id = p_user;
end $$;

grant execute on function moderation_queue(), moderate(uuid, text), unban_user(uuid) to authenticated;

-- ---------------------------------------------------------------- App-Einstellungen

-- Mindestversion der App (Build-Nummer aus pubspec.yaml, "1.2.0+7" → 7). Ältere Apps zeigen
-- "Bitte aktualisieren". Erhöhen, wenn eine Migration alte App-Versionen bricht.
create table app_settings (key text primary key, value text not null);
alter table app_settings enable row level security;
insert into app_settings (key, value) values ('min_build', '1');

create function client_config() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'min_build', coalesce((select value::int from app_settings where key = 'min_build'), 0)
  );
$$;

grant execute on function client_config() to anon, authenticated;

-- ---------------------------------------------------------------- Rechte

revoke execute on function
  _check_text(text), _blocks_text_guard(), _tables_text_guard(), _require_admin()
  from public, anon, authenticated;
