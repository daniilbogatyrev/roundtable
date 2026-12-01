-- Konten: Registrierung mit E-Mail, Passwort und eindeutigem Nutzernamen; Konto-Löschung.

-- ---------------------------------------------------------------- Nutzername

alter table profiles add column username text unique
  check (username ~ '^[a-z0-9_]{3,20}$');

-- Profil beim Registrieren anlegen. Nutzername und Anzeigename kommen aus den Metadaten,
-- die der Client bei signUp mitschickt. Ein ungültiger oder vergebener Name lässt die
-- Registrierung scheitern; der Client prüft deshalb vorher mit username_available().
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  u text := lower(nullif(trim(new.raw_user_meta_data ->> 'username'), ''));
begin
  insert into profiles (id, username, display_name)
  values (
    new.id,
    u,
    coalesce(nullif(left(trim(new.raw_user_meta_data ->> 'display_name'), 40), ''), u, 'Anon')
  );
  return new;
end $$;

create function username_available(p_username text) returns boolean
language sql stable security definer set search_path = public as $$
  select lower(trim(p_username)) ~ '^[a-z0-9_]{3,20}$'
     and not exists (select 1 from profiles where username = lower(trim(p_username)));
$$;

grant execute on function username_available(text) to anon, authenticated;

-- Eigenes Profil: nur der Anzeigename ist änderbar, der Nutzername bleibt fest.
create function update_display_name(p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update profiles set display_name = left(trim(p_name), 40) where id = _uid();
end $$;

grant execute on function update_display_name(text) to authenticated;
drop policy profiles_update on profiles;

-- ---------------------------------------------------------------- Konto löschen

-- Wer einen Table eröffnet hat, soll beim Löschen nicht die Beiträge aller anderen mitnehmen:
-- der Table bleibt, nur der Host fällt weg. Eigene Blöcke bleiben anonym erhalten
-- (blocks.author_id ist bereits "on delete set null").
alter table tables alter column host_id drop not null;
alter table tables drop constraint tables_host_id_fkey;
alter table tables add constraint tables_host_id_fkey
  foreign key (host_id) references profiles on delete set null;

-- Löscht das eigene Konto vollständig (von App Store und Play Store verlangt).
create function delete_my_account() returns void
language plpgsql security definer set search_path = public, auth as $$
declare u uuid := _uid();
begin
  delete from auth.users where id = u;
end $$;

grant execute on function delete_my_account() to authenticated;
