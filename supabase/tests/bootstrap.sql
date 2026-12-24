-- What production had that the migration files do not create. tool/test-db.sh runs this file before
-- every migration with `-v before=NNN`; each section names the migration it helps and why.
\set ON_ERROR_STOP on
select :'before' = '001' as before_001, :'before' = '012' as before_012, :'before' = '031' as before_031,
       :'before' = '040' as before_040 \gset

-- 001: a Supabase project starts with these roles, pgcrypto in `extensions`, and public functions
-- executable by the API roles unless a migration revokes them.
\if :before_001
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema extensions;
grant usage on schema extensions to public;
create extension pgcrypto with schema extensions;
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
\endif

-- 012: the trial institution was created by hand; no migration inserts it, and the self-checks in
-- 032-035 sign in through it.
\if :before_012
insert into nazaha.institutions(code, name) values ('demo', 'جامعة تجريبية');
\endif

-- 031: its patches match the declarations of nazaha.auth and nz_login as they were laid out on the
-- server (one line); 008 and 013 in this repository lay them out one variable per line.
\if :before_031
do $$
declare fix record; def text;
begin
  for fix in select * from (values
    ('nazaha.auth(text,text[])'::regprocedure,
     E'declare\n  r nazaha.ctx;\n  v_hash bytea;\n  v_last timestamptz;\n  v_dev_revoked timestamptz;\n',
     E'declare r nazaha.ctx; v_hash bytea; v_last timestamptz; v_dev_revoked timestamptz;\n'),
    ('public.nz_login(text,text,text,jsonb,text)'::regprocedure,
     E'declare\n  v_inst uuid;\n  a nazaha.accounts;\n',
     E'declare v_inst uuid; a nazaha.accounts;\n')) v(fn, repo, live)
  loop
    def := pg_get_functiondef(fix.fn);
    if position(fix.repo in def) = 0 then raise exception 'bootstrap: % is not laid out as expected', fix.fn; end if;
    execute replace(def, fix.repo, fix.live);
  end loop;
end $$;
\endif

-- 040: its patch of nz_admin_upsert_staff matches the server's text, which lacks a comment that 026 has
-- in this repository.
\if :before_040
do $$
declare
  fn regprocedure := 'public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)';
  repo text := 'p_id := v_id;  -- convert the mistaken student account';
  def text := pg_get_functiondef(fn);
begin
  if position(repo in def) = 0 then raise exception 'bootstrap: % is not laid out as expected', fn; end if;
  execute replace(def, repo, 'p_id := v_id;');
end $$;
\endif
