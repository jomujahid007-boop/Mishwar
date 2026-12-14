-- PostgreSQL test harness that emulates the minimum Supabase Auth surface.
do $$ begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema if not exists auth;
create table if not exists auth.users(
  id uuid primary key,
  email text,
  phone text,
  email_confirmed_at timestamptz,
  phone_confirmed_at timestamptz,
  raw_user_meta_data jsonb not null default '{}'::jsonb
);
create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid;
$$;
create or replace function auth.jwt() returns jsonb
language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb;
$$;
grant usage on schema auth to anon,authenticated;
grant execute on function auth.uid() to anon,authenticated;
grant execute on function auth.jwt() to anon,authenticated;

-- Minimal Storage schema used by the integration tests; Supabase provides these objects in hosted projects.
create schema if not exists storage;
create table if not exists storage.buckets(
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table if not exists storage.objects(
  id uuid primary key,
  bucket_id text not null references storage.buckets(id),
  name text not null,
  owner uuid,
  created_at timestamptz not null default now(),
  unique(bucket_id,name)
);
create or replace function storage.foldername(name text) returns text[]
language sql immutable as $fn$
  select case when array_length(string_to_array(name,'/'),1)>1
    then (string_to_array(name,'/'))[1:array_length(string_to_array(name,'/'),1)-1]
    else array[]::text[] end;
$fn$;
alter table storage.objects enable row level security;
grant select,insert,delete on storage.objects to authenticated;
grant usage on schema storage to anon,authenticated;
grant execute on function storage.foldername(text) to anon,authenticated;
