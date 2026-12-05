-- Zustandsautomat der Phasen-Engine als Datenbank-Regel.
-- Die Übergänge entstehen in advance_branch(), _start_suggesting() und _maybe_start(). Dieser
-- Trigger sichert zusätzlich ab, dass kein Code (auch kein künftiger) einen Branch in einen
-- unerlaubten Zustand versetzt, z. B. einen geschlossenen Table wieder öffnet.
--
--   lobby ──▶ suggesting ──▶ voting ──▶ forking
--                 ▲  │          │  │       │  │
--                 │  ▼          │  │       │  ▼
--                 │ closed ◀────┼──┼───────┘ closed
--                 └─────────────┴──┘ (neue Runde)

create function _check_phase_transition() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    -- Neue Branches: Tables starten in der Lobby, Forks direkt in der Vorschlagsphase.
    if new.phase not in ('lobby', 'suggesting') then
      raise exception 'invalid initial phase %', new.phase;
    end if;
    return new;
  end if;

  if new.phase is distinct from old.phase and (old.phase, new.phase) not in (
       ('lobby',      'suggesting'),
       ('suggesting', 'voting'),
       ('suggesting', 'closed'),
       ('voting',     'suggesting'),
       ('voting',     'forking'),
       ('forking',    'suggesting'),
       ('forking',    'closed')) then
    raise exception 'invalid phase transition % -> %', old.phase, new.phase;
  end if;
  return new;
end $$;

create trigger branches_phase_transition
  before insert or update of phase on branches
  for each row execute function _check_phase_transition();

revoke execute on function _check_phase_transition() from public, anon, authenticated;
