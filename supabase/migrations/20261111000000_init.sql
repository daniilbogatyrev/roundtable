-- Roundtable: Schema, Row-Level-Security und Phasen-Engine.
-- Alle Schreibzugriffe laufen über SECURITY-DEFINER-Funktionen, damit die Spielregeln
-- serverseitig durchgesetzt werden und der Client nichts manipulieren kann.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- Tabellen

create table profiles (
  id           uuid primary key references auth.users on delete cascade,
  display_name text not null default 'Anon' check (char_length(display_name) between 1 and 40),
  created_at   timestamptz not null default now()
);

create table tables (
  id              uuid primary key default gen_random_uuid(),
  host_id         uuid not null references profiles on delete cascade,
  title           text not null check (char_length(title) between 3 and 200),
  rules           text not null default '' check (char_length(rules) <= 2000),
  join_code       text not null unique,
  suggestion_secs int  not null default 300 check (suggestion_secs between 30 and 604800),
  voting_secs     int  not null default 600 check (voting_secs between 30 and 604800),
  fork_secs       int  not null default 60  check (fork_secs between 0 and 86400),
  min_players     int  not null default 3   check (min_players between 2 and 1000),
  is_public       boolean not null default false,
  created_at      timestamptz not null default now()
);

-- Ein Branch ist ein Strang des Gesprächs. Jeder Table startet mit einem Haupt-Branch
-- (origin_block_id is null); Forks erzeugen weitere Branches.
create table branches (
  id               uuid primary key default gen_random_uuid(),
  table_id         uuid not null references tables on delete cascade,
  origin_block_id  uuid,
  head_block_id    uuid,
  phase            text not null default 'lobby'
                   check (phase in ('lobby', 'suggesting', 'voting', 'forking', 'closed')),
  round            int  not null default 1,
  phase_started_at timestamptz not null default now(),
  phase_ends_at    timestamptz,
  created_at       timestamptz not null default now()
);
create index on branches (table_id);

create table branch_members (
  branch_id uuid not null references branches on delete cascade,
  user_id   uuid not null references profiles on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (branch_id, user_id)
);
create index on branch_members (user_id);

create table blocks (
  id              uuid primary key default gen_random_uuid(),
  table_id        uuid not null references tables on delete cascade,
  branch_id       uuid not null references branches on delete cascade,
  parent_block_id uuid references blocks on delete set null,
  author_id       uuid references profiles on delete set null,
  body            text not null check (char_length(body) between 1 and 2000),
  round           int  not null,
  is_none         boolean not null default false,
  status          text not null default 'proposed'
                  check (status in ('proposed', 'winner', 'forked', 'dropped')),
  votes_count     int  not null default 0,
  created_at      timestamptz not null default now()
);
create index on blocks (branch_id, round);
create index on blocks (parent_block_id);
-- Pro Runde darf jede Person nur einen Vorschlag einreichen.
create unique index blocks_one_per_round on blocks (branch_id, round, author_id) where not is_none;

alter table branches add foreign key (origin_block_id) references blocks on delete set null;
alter table branches add foreign key (head_block_id)   references blocks on delete set null;

create table votes (
  branch_id uuid not null references branches on delete cascade,
  round     int  not null,
  user_id   uuid not null references profiles on delete cascade,
  block_id  uuid not null references blocks on delete cascade,
  primary key (branch_id, round, user_id)
);

create table fork_choices (
  branch_id uuid not null references branches on delete cascade,
  round     int  not null,
  user_id   uuid not null references profiles on delete cascade,
  block_id  uuid not null references blocks on delete cascade,
  primary key (branch_id, round, user_id)
);

create table table_bans (
  table_id uuid not null references tables on delete cascade,
  user_id  uuid not null references profiles on delete cascade,
  primary key (table_id, user_id)
);

-- Moderation (von Apple/Google für nutzergenerierte Inhalte verlangt).
create table reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references profiles on delete cascade,
  block_id    uuid not null references blocks on delete cascade,
  reason      text not null check (char_length(reason) between 1 and 500),
  created_at  timestamptz not null default now()
);

create table user_blocks (
  blocker_id uuid not null references profiles on delete cascade,
  blocked_id uuid not null references profiles on delete cascade,
  primary key (blocker_id, blocked_id)
);

-- ---------------------------------------------------------------- Profil automatisch anlegen

create function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, display_name)
  values (new.id, coalesce(nullif(left(new.raw_user_meta_data ->> 'display_name', 40), ''), 'Anon'));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- ---------------------------------------------------------------- Hilfsfunktionen für RLS

create function is_branch_member(p_branch uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from branch_members where branch_id = p_branch and user_id = auth.uid());
$$;

create function is_table_member(p_table uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from branch_members m join branches b on b.id = m.branch_id
    where b.table_id = p_table and m.user_id = auth.uid()
  );
$$;

create function is_public_table(p_table uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_public from tables where id = p_table), false);
$$;

-- Vorschläge sind während der Vorschlagsphase der aktuellen Runde für andere unsichtbar.
create function proposals_revealed(p_branch uuid, p_round int) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from branches b
    where b.id = p_branch and (b.phase <> 'suggesting' or b.round > p_round)
  );
$$;

-- ---------------------------------------------------------------- Row-Level-Security

alter table profiles       enable row level security;
alter table tables         enable row level security;
alter table branches       enable row level security;
alter table branch_members enable row level security;
alter table blocks         enable row level security;
alter table votes          enable row level security;
alter table fork_choices   enable row level security;
alter table table_bans     enable row level security;
alter table reports        enable row level security;
alter table user_blocks    enable row level security;

create policy profiles_read on profiles for select to authenticated using (true);
create policy profiles_update on profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy tables_read on tables for select to authenticated
  using (is_public or host_id = auth.uid() or is_table_member(id));

create policy branches_read on branches for select to authenticated
  using (is_public_table(table_id) or is_table_member(table_id));

create policy members_read on branch_members for select to authenticated
  using (user_id = auth.uid() or is_branch_member(branch_id));

create policy blocks_read on blocks for select to authenticated
  using (
    author_id = auth.uid()
    or (status in ('winner', 'forked') and (is_public_table(table_id) or is_table_member(table_id)))
    or (status in ('proposed', 'dropped') and is_branch_member(branch_id)
        and proposals_revealed(branch_id, round))
  );

-- Stimmen sind geheim: man sieht nur die eigenen. Ergebnisse stehen nach der Runde in blocks.votes_count.
create policy votes_read on votes for select to authenticated using (user_id = auth.uid());
create policy fork_choices_read on fork_choices for select to authenticated using (user_id = auth.uid());
create policy user_blocks_rw on user_blocks for all to authenticated
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- ---------------------------------------------------------------- Phasen-Engine (intern)

create function gen_join_code() returns text language plpgsql as $$
declare
  chars text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  code  text;
begin
  loop
    code := '';
    for i in 1..6 loop
      code := code || substr(chars, 1 + floor(random() * length(chars))::int, 1);
    end loop;
    exit when not exists (select 1 from tables where join_code = code);
  end loop;
  return code;
end $$;

-- Mitglieder, die in der aktuellen Phase handeln dürfen (Nachrücker erst in der nächsten Phase).
create function active_member_count(p_branch uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from branch_members m join branches b on b.id = m.branch_id
  where m.branch_id = p_branch and (b.phase = 'lobby' or m.joined_at <= b.phase_started_at);
$$;

create function _start_suggesting(p_branch uuid, p_next_round boolean) returns void
language plpgsql security definer set search_path = public as $$
declare t tables;
begin
  select ta.* into t from tables ta join branches b on b.table_id = ta.id where b.id = p_branch;
  update branches
     set phase = 'suggesting',
         round = round + case when p_next_round then 1 else 0 end,
         phase_started_at = now(),
         phase_ends_at = now() + make_interval(secs => t.suggestion_secs)
   where id = p_branch;
end $$;

create function _maybe_start(p_branch uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b branches; t tables; n int;
begin
  select * into b from branches where id = p_branch for update;
  if b.phase <> 'lobby' then return; end if;
  select * into t from tables where id = b.table_id;
  select count(*) into n from branch_members where branch_id = p_branch;
  if n >= t.min_players then
    perform _start_suggesting(p_branch, false);
  end if;
end $$;

-- Führt alle fälligen Phasenwechsel eines Branches aus. Idempotent; wird von Clients und
-- vom Cron-Job aufgerufen.
create function advance_branch(p_branch uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  b        branches;
  t        tables;
  win      blocks;
  lb       blocks;
  nb_id    uuid;
  active   int;
  done     boolean;
  has_forks boolean;
  guard    int := 0;
begin
  loop
    guard := guard + 1;
    exit when guard > 5;

    select * into b from branches where id = p_branch for update;
    exit when b.id is null or b.phase in ('lobby', 'closed');
    select * into t from tables where id = b.table_id;
    active := active_member_count(p_branch);

    done := b.phase_ends_at <= now();
    if not done and b.phase = 'suggesting' then
      done := (select count(*) from blocks where branch_id = b.id and round = b.round and not is_none) >= active;
    elsif not done and b.phase = 'voting' then
      done := (select count(*) from votes where branch_id = b.id and round = b.round) >= active;
    end if;
    exit when not done;

    if b.phase = 'suggesting' then
      if not exists (select 1 from blocks where branch_id = b.id and round = b.round and not is_none) then
        -- Niemand hat etwas vorgeschlagen: der Table endet.
        update branches set phase = 'closed', phase_ends_at = null where id = b.id;
      else
        insert into blocks (table_id, branch_id, parent_block_id, author_id, body, round, is_none)
        values (b.table_id, b.id, b.head_block_id, null, 'None of these', b.round, true);
        update branches
           set phase = 'voting', phase_started_at = now(),
               phase_ends_at = now() + make_interval(secs => t.voting_secs)
         where id = b.id;
      end if;

    elsif b.phase = 'voting' then
      update blocks bl
         set votes_count = (select count(*) from votes v where v.block_id = bl.id)
       where bl.branch_id = b.id and bl.round = b.round;

      -- Gleichstand: "None of these" verliert, sonst gewinnt der frühere Vorschlag.
      select * into win from blocks
       where branch_id = b.id and round = b.round and status = 'proposed'
       order by votes_count desc, is_none asc, created_at asc limit 1;

      if win.id is null or win.votes_count = 0 or win.is_none then
        -- Kein Konsens: dieselbe Position wird noch einmal diskutiert.
        update blocks set status = 'dropped'
         where branch_id = b.id and round = b.round and status = 'proposed';
        perform _start_suggesting(b.id, true);
      else
        update blocks set status = 'winner' where id = win.id;
        update branches set head_block_id = win.id where id = b.id;
        select exists (
          select 1 from blocks
           where branch_id = b.id and round = b.round and status = 'proposed'
             and not is_none and votes_count > 0
        ) into has_forks;
        if has_forks and t.fork_secs > 0 then
          update branches
             set phase = 'forking', phase_started_at = now(),
                 phase_ends_at = now() + make_interval(secs => t.fork_secs)
           where id = b.id;
        else
          update blocks set status = 'dropped'
           where branch_id = b.id and round = b.round and status = 'proposed';
          perform _start_suggesting(b.id, true);
        end if;
      end if;

    elsif b.phase = 'forking' then
      -- Ein Fork entsteht, wenn mindestens zwei Personen demselben unterlegenen Block folgen.
      for lb in
        select bl.* from blocks bl
         where bl.branch_id = b.id and bl.round = b.round and bl.status = 'proposed' and not bl.is_none
           and (select count(*) from fork_choices f where f.block_id = bl.id) >= 2
      loop
        insert into branches (table_id, origin_block_id, head_block_id, phase, round,
                              phase_started_at, phase_ends_at)
        values (b.table_id, lb.id, lb.id, 'suggesting', b.round + 1, now(),
                now() + make_interval(secs => t.suggestion_secs))
        returning id into nb_id;

        update blocks set status = 'forked', branch_id = nb_id where id = lb.id;

        insert into branch_members (branch_id, user_id, joined_at)
        select nb_id, f.user_id, now() - interval '1 second' from fork_choices f where f.block_id = lb.id;

        delete from branch_members
         where branch_id = b.id
           and user_id in (select user_id from fork_choices where block_id = lb.id);
      end loop;

      update blocks set status = 'dropped'
       where branch_id = b.id and round = b.round and status = 'proposed';

      if exists (select 1 from branch_members where branch_id = b.id) then
        perform _start_suggesting(b.id, true);
      else
        update branches set phase = 'closed', phase_ends_at = null where id = b.id;
      end if;
    end if;
  end loop;

  return (select phase from branches where id = p_branch);
end $$;

-- Für pg_cron: alle fälligen Branches voranbringen.
create function tick_all() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select id from branches
           where phase in ('suggesting', 'voting', 'forking') and phase_ends_at <= now()
  loop
    perform advance_branch(r.id);
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function tick_all() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('roundtable-tick', '* * * * *', 'select public.tick_all()');
  end if;
end $$;

-- ---------------------------------------------------------------- Öffentliche API (RPC)

create function _uid() returns uuid language plpgsql stable as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  return auth.uid();
end $$;

create function create_table(
  p_title text, p_rules text default '', p_suggestion_secs int default 300,
  p_voting_secs int default 600, p_fork_secs int default 60,
  p_min_players int default 3, p_is_public boolean default false
) returns tables
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid(); t tables; b_id uuid;
begin
  insert into tables (host_id, title, rules, join_code, suggestion_secs, voting_secs,
                      fork_secs, min_players, is_public)
  values (u, trim(p_title), coalesce(p_rules, ''), gen_join_code(), p_suggestion_secs,
          p_voting_secs, p_fork_secs, p_min_players, p_is_public)
  returning * into t;
  insert into branches (table_id) values (t.id) returning id into b_id;
  insert into branch_members (branch_id, user_id) values (b_id, u);
  return t;
end $$;

-- Tritt dem Haupt-Branch eines Tables bei und gibt die Branch-ID zurück.
create function join_table(p_code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid(); t tables; b_id uuid;
begin
  select * into t from tables where join_code = upper(trim(p_code));
  if t.id is null then raise exception 'table not found'; end if;
  if exists (select 1 from table_bans where table_id = t.id and user_id = u) then
    raise exception 'you were removed from this table';
  end if;
  -- Wer schon in einem Branch dieses Tables sitzt, bekommt diesen zurück.
  select m.branch_id into b_id from branch_members m join branches b on b.id = m.branch_id
   where b.table_id = t.id and m.user_id = u limit 1;
  if b_id is not null then return b_id; end if;

  select id into b_id from branches where table_id = t.id and origin_block_id is null;
  if (select phase from branches where id = b_id) = 'closed' then
    raise exception 'table is closed';
  end if;
  insert into branch_members (branch_id, user_id) values (b_id, u);
  perform _maybe_start(b_id);
  return b_id;
end $$;

-- Der Host kann früher starten, sobald mindestens zwei Personen da sind.
create function start_table(p_branch uuid) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid();
begin
  if not exists (select 1 from branches b join tables t on t.id = b.table_id
                  where b.id = p_branch and t.host_id = u and b.phase = 'lobby') then
    raise exception 'only the host can start a table in the lobby';
  end if;
  if (select count(*) from branch_members where branch_id = p_branch) < 2 then
    raise exception 'at least two players are required';
  end if;
  perform _start_suggesting(p_branch, false);
end $$;

create function submit_block(p_branch uuid, p_body text) returns blocks
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid(); b branches; bl blocks;
begin
  perform advance_branch(p_branch);
  select * into b from branches where id = p_branch;
  if b.phase <> 'suggesting' then raise exception 'not in suggestion phase'; end if;
  if not exists (select 1 from branch_members where branch_id = p_branch and user_id = u
                  and joined_at <= b.phase_started_at) then
    raise exception 'you can act from the next phase';
  end if;
  insert into blocks (table_id, branch_id, parent_block_id, author_id, body, round)
  values (b.table_id, b.id, b.head_block_id, u, trim(p_body), b.round)
  returning * into bl;
  perform advance_branch(p_branch);
  return bl;
end $$;

create function cast_vote(p_branch uuid, p_block uuid) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid(); b branches;
begin
  perform advance_branch(p_branch);
  select * into b from branches where id = p_branch;
  if b.phase <> 'voting' then raise exception 'not in voting phase'; end if;
  if not exists (select 1 from branch_members where branch_id = p_branch and user_id = u
                  and joined_at <= b.phase_started_at) then
    raise exception 'you can act from the next phase';
  end if;
  if not exists (select 1 from blocks where id = p_block and branch_id = p_branch and round = b.round
                  and status = 'proposed' and author_id is distinct from u) then
    raise exception 'invalid block';
  end if;
  insert into votes (branch_id, round, user_id, block_id) values (p_branch, b.round, u, p_block)
  on conflict (branch_id, round, user_id) do update set block_id = excluded.block_id;
  perform advance_branch(p_branch);
end $$;

-- Wer für einen unterlegenen Block gestimmt hat, kann ihm in einen Fork folgen.
create function join_fork(p_branch uuid, p_block uuid) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid(); b branches;
begin
  perform advance_branch(p_branch);
  select * into b from branches where id = p_branch;
  if b.phase <> 'forking' then raise exception 'not in fork phase'; end if;
  if not exists (select 1 from votes where branch_id = p_branch and round = b.round
                  and user_id = u and block_id = p_block) then
    raise exception 'you can only fork a block you voted for';
  end if;
  if not exists (select 1 from blocks where id = p_block and status = 'proposed' and not is_none) then
    raise exception 'block cannot be forked';
  end if;
  insert into fork_choices (branch_id, round, user_id, block_id) values (p_branch, b.round, u, p_block)
  on conflict (branch_id, round, user_id) do update set block_id = excluded.block_id;
end $$;

create function leave_branch(p_branch uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from branch_members where branch_id = p_branch and user_id = _uid();
end $$;

create function kick_member(p_branch uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t tables;
begin
  select ta.* into t from tables ta join branches b on b.table_id = ta.id where b.id = p_branch;
  if t.host_id is distinct from _uid() then raise exception 'only the host can remove players'; end if;
  if p_user = t.host_id then raise exception 'the host cannot be removed'; end if;
  delete from branch_members where branch_id = p_branch and user_id = p_user;
  insert into table_bans (table_id, user_id) values (t.id, p_user) on conflict do nothing;
end $$;

create function report_block(p_block uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := _uid();
begin
  if not exists (select 1 from blocks where id = p_block) then raise exception 'block not found'; end if;
  insert into reports (reporter_id, block_id, reason) values (u, p_block, left(trim(p_reason), 500));
end $$;

-- Kette eines Branches vom neuesten bis zum ersten Block (RLS des Aufrufers gilt).
create function get_chain(p_branch uuid) returns setof blocks
language sql stable security invoker set search_path = public as $$
  with recursive chain as (
    select bl.*, 0 as depth from blocks bl
     where bl.id = (select head_block_id from branches where id = p_branch)
    union all
    select p.*, c.depth + 1 from blocks p join chain c on p.id = c.parent_block_id
  )
  select id, table_id, branch_id, parent_block_id, author_id, body, round, is_none, status,
         votes_count, created_at
    from chain order by depth;
$$;

grant execute on function
  create_table(text, text, int, int, int, int, boolean), join_table(text), start_table(uuid),
  submit_block(uuid, text), cast_vote(uuid, uuid), join_fork(uuid, uuid), leave_branch(uuid),
  kick_member(uuid, uuid), report_block(uuid, text), get_chain(uuid), advance_branch(uuid)
  to authenticated;

-- ---------------------------------------------------------------- Realtime

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table branches, blocks, branch_members;
  end if;
end $$;
