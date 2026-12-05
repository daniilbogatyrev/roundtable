-- Minimaler Ersatz für Supabase-Auth, damit die Migration in reinem Postgres getestet werden kann.
create role anon nologin;
create role authenticated nologin;
create schema auth;
create table auth.users (
  id uuid primary key default gen_random_uuid(), raw_user_meta_data jsonb,
  -- weitere Spalten wie in Supabase, damit Migrationen Konten anlegen können (Bots)
  instance_id uuid, aud text, role text, email text, encrypted_password text, raw_app_meta_data jsonb,
  created_at timestamptz, updated_at timestamptz, confirmation_token text, recovery_token text,
  email_change_token_new text, email_change text
);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated, anon;
grant usage on schema public to authenticated, anon;
