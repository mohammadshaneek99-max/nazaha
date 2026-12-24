-- Sign-in with the university's Google Workspace account. A university lists the Workspace domains
-- Google puts in a verified token's `hd` claim; the account lands in the university that lists the
-- domain, and only when its address is on a domain that same university owns. From there the rules
-- are the ones Microsoft sign-in has: the shared part of both now lives in one place.
-- Applies after 044 (domain helpers, owner edit) and 046 (sign-in methods).
-- Rollback: supabase/rollback/047_google_login.sql

-- 1. Google on a university: its Workspace domains, and whether students enrol themselves at first sign-in.
alter table nazaha.institutions
  add column google_domains text[] not null default '{}',
  add column google_auto_enroll boolean not null default false;

-- The method list is extended, not restated, so methods added by other migrations stay.
do $m$
declare v_methods text[];
begin
  select array_agg(distinct m[1]) into v_methods
  from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''', 'g') m
  where c.conrelid = 'nazaha.institutions'::regclass and c.conname = 'institutions_login_method_check';
  if v_methods is null then raise exception 'institutions_login_method_check not found'; end if;
  alter table nazaha.institutions drop constraint institutions_login_method_check;
  execute format('alter table nazaha.institutions add constraint institutions_login_method_check check (login_method in (%s))',
                 (select string_agg(quote_literal(x), ', ') from unnest(v_methods || 'google'::text) x));
end $m$;

-- 2. An address is the university's when it is on its mail domains or on one of its Workspace domains.
create function nazaha.owns_google_address(i nazaha.institutions, p_domain text) returns boolean
language sql immutable set search_path = '' as $$
  select nazaha.owns_mail_domain(i, p_domain) or coalesce(p_domain = any(i.google_domains), false)
$$;
revoke all on function nazaha.owns_google_address(nazaha.institutions, text) from public;

-- A Workspace domain belongs to one university, and never sits inside another university's domains.
-- Runs on mail-domain changes too, so the overlap cannot be created from the other side.
create function nazaha.tg_institution_google() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from unnest(new.google_domains) d where not nazaha.mail_domain_ok(d))
     or (select count(*) <> count(distinct d) from unnest(new.google_domains) d) then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;

  -- The same lock as the tenant and mail-domain check, so the two cannot interleave.
  perform pg_advisory_xact_lock(hashtext('nazaha.institution_identity'));
  if exists (
    select 1 from nazaha.institutions o
    where o.id <> new.id
      and (o.google_domains && new.google_domains
        or exists (select 1 from unnest(new.google_domains) d where nazaha.owns_mail_domain(o, d))
        or exists (select 1 from unnest(o.google_domains) d where nazaha.owns_mail_domain(new, d)))) then
    raise exception 'NZ_DOMAIN_TAKEN' using errcode = '23505';
  end if;
  return new;
end $$;
revoke all on function nazaha.tg_institution_google() from public;

create trigger institution_google
before insert or update of google_domains, email_domain, ms_domains on nazaha.institutions
for each row execute function nazaha.tg_institution_google();

-- 3. The university of a Google account: the one that lists the token's Workspace domain, and only
--    when the address is its own. Domains are exclusive, so at most one university matches.
create function nazaha.google_institution(p_domain text, p_email text) returns uuid
language sql stable set search_path = '' as $$
  select i.id from nazaha.institutions i
  where lower(coalesce(p_domain, '')) = any(i.google_domains)
    and nazaha.owns_google_address(i, split_part(lower(trim(coalesce(p_email, ''))), '@', 2))
$$;
revoke all on function nazaha.google_institution(text, text) from public;

-- Why google_institution found nothing: no joined university lists the Workspace domain, or one
-- does and the address is not its own (p_mismatch, the caller's own refusal).
create function nazaha.google_refusal(p_domain text, p_mismatch text) returns text
language sql stable set search_path = '' as $$
  select case when exists (select 1 from nazaha.institutions i where lower(coalesce(p_domain, '')) = any(i.google_domains))
              then p_mismatch else 'NZ_UNIVERSITY_NOT_JOINED' end
$$;
revoke all on function nazaha.google_refusal(text, text) from public;

-- 4. What follows once the identity provider has named the university, whichever provider it was.
--    Taken unchanged from nz_login_external; only the auto-enrol switch and the event's `via` are the caller's.
create function nazaha.external_login(
  i nazaha.institutions, p_email text, p_device jsonb, p_name text, p_auto_enroll boolean, p_via text)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  a nazaha.accounts;
  v_local text := split_part(p_email, '@', 1);
  v_domain text := split_part(p_email, '@', 2);
  v_student_domain boolean := v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%';
  v_num text;
  v_name text := left(nullif(trim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')), ''), 120);
begin
  select * into a from nazaha.accounts where institution_id = i.id and lower(email) = p_email limit 1;
  if found then
    if a.deleted_at is not null and p_auto_enroll and a.role = 'student' then
      update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = a.id;
    elsif a.deleted_at is not null or not a.active then
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
    return nazaha.issue_login(a.id, p_device);
  end if;

  if not p_auto_enroll then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;
  -- Only students enrol themselves: the part before @ is a student number, or the domain is a students' one.
  if not (v_local ~ '^\d{4,12}$' or v_student_domain) then
    raise exception 'NZ_STAFF_NOT_ADDED' using errcode = '28000';
  end if;

  -- A student the university added by number, before any address was known, takes this address.
  if v_local ~ '^\d{4,12}$' and v_student_domain then
    v_num := v_local;
    select * into a from nazaha.accounts where institution_id = i.id and university_number = v_num;
    if found then
      if a.role = 'student' and a.email is null and a.active and a.deleted_at is null then
        update nazaha.accounts set email = p_email, updated_at = now() where id = a.id;
        return nazaha.issue_login(a.id, p_device);
      end if;
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
  end if;

  insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
  values (i.id, 'student', v_num, coalesce(v_name, v_local), p_email)
  returning * into a;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (a.id, a.id, 'self_enrolled', jsonb_build_object('via', p_via), 'system');
  return nazaha.issue_login(a.id, p_device);
end $function$;
revoke all on function nazaha.external_login(nazaha.institutions, text, jsonb, text, boolean, text) from public;

-- The panel takes only an admin or a dean the university already has.
create function nazaha.external_panel_login(i nazaha.institutions, p_email text, p_device jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare a nazaha.accounts;
begin
  select * into a from nazaha.accounts
  where institution_id = i.id and lower(email) = p_email and role in ('admin','dean') and active and deleted_at is null;
  if not found then raise exception 'NZ_NOT_ADMIN' using errcode = '28000'; end if;
  return nazaha.issue_login(a.id, coalesce(p_device, '{}'::jsonb));
end $function$;
revoke all on function nazaha.external_panel_login(nazaha.institutions, text, jsonb) from public;

-- 5. Existing functions are changed by edits, so what other migrations put in them stays; an edit
--    that no longer finds its text stops the migration. The helper lives in pg_temp and is dropped below.
create function pg_temp.nz_edit(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_from in d) = 0 then raise exception 'EDIT_MISS % : %', p_fn, left(p_from, 60); end if;
  if position(p_from in d) <> length(d) - position(reverse(p_from) in reverse(d)) - length(p_from) + 2 then
    raise exception 'EDIT_AMBIGUOUS % : %', p_fn, left(p_from, 60);
  end if;
  execute replace(d, p_from, p_to);
end $f$;

do $m$
begin
  -- Production and the repository carry this function with different comment lines, so the comments
  -- are dropped first and the edit below matches on code alone.
  execute regexp_replace(pg_get_functiondef('public.nz_login_external(text,jsonb,text,text)'::regprocedure),
                         E'\n[ \t]*--[^\n]*', '', 'g');
  -- Microsoft sign-in keeps its own resolution and hands over to the shared part. The body goes
  -- first: the variables it used can only be dropped once nothing reads them.
  perform pg_temp.nz_edit('public.nz_login_external(text,jsonb,text,text)',
    $a$
  select * into a from nazaha.accounts where institution_id = i.id and lower(email) = v_email limit 1;
  if found then
    if a.deleted_at is not null and i.ms_auto_enroll and a.role = 'student' then
      update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = a.id;
    elsif a.deleted_at is not null or not a.active then
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
    return nazaha.issue_login(a.id, p_device);
  end if;

  if not i.ms_auto_enroll then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;
  if not (v_local ~ '^\d{4,12}$' or v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    raise exception 'NZ_STAFF_NOT_ADDED' using errcode = '28000';
  end if;

  if v_local ~ '^\d{4,12}$' and (v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    v_num := v_local;
    select * into a from nazaha.accounts where institution_id = i.id and university_number = v_num;
    if found then
      if a.role = 'student' and a.email is null and a.active and a.deleted_at is null then
        update nazaha.accounts set email = v_email, updated_at = now() where id = a.id;
        return nazaha.issue_login(a.id, p_device);
      end if;
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
  end if;

  insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
  values (i.id, 'student', v_num, coalesce(v_name, v_local), v_email)
  returning * into a;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (a.id, a.id, 'self_enrolled', jsonb_build_object('via', 'microsoft'), 'system');
  return nazaha.issue_login(a.id, p_device);
end$a$,
    $b$  return nazaha.external_login(i, v_email, p_device, p_name, i.ms_auto_enroll, 'microsoft');
end$b$);
  perform pg_temp.nz_edit('public.nz_login_external(text,jsonb,text,text)',
    $a$  i nazaha.institutions;
  a nazaha.accounts;
  v_email text := lower(trim(coalesce(p_email, '')));
  v_local text := split_part(v_email, '@', 1);
  v_domain text := split_part(v_email, '@', 2);
  v_num text;
  v_name text := left(nullif(trim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')), ''), 120);
begin$a$,
    $b$  i nazaha.institutions;
  v_email text := lower(trim(coalesce(p_email, '')));
begin$b$);
  perform pg_temp.nz_edit('public.nz_panel_login_external(text,text,jsonb)',
    $a$  select * into a from nazaha.accounts
  where institution_id = i.id and lower(email) = v_email and role in ('admin','dean') and active and deleted_at is null;
  if not found then raise exception 'NZ_NOT_ADMIN' using errcode = '28000'; end if;
  return nazaha.issue_login(a.id, coalesce(p_device, '{}'::jsonb));
end$a$,
    $b$  return nazaha.external_panel_login(i, v_email, p_device);
end$b$);
  perform pg_temp.nz_edit('public.nz_panel_login_external(text,text,jsonb)',
    $a$declare i nazaha.institutions; a nazaha.accounts; v_email$a$,
    $b$declare i nazaha.institutions; v_email$b$);

  -- An address on a Workspace domain finds its university on the sign-in screen.
  perform pg_temp.nz_edit('public.nz_login_route(text)',
    $a$  where v_domain = any(ms_domains)
     or v_domain = lower(email_domain)$a$,
    $b$  where v_domain = any(ms_domains)
     or v_domain = any(google_domains)
     or v_domain = lower(email_domain)$b$);

  -- The app reads the Google client ids next to the Microsoft one.
  perform pg_temp.nz_edit('public.nz_app_config()',
    $a$    'demo_button', coalesce($a$,
    $b$    'google', coalesce((select value from nazaha.app_config where key = 'google'), jsonb_build_object('enabled', false)),
    'demo_button', coalesce($b$);

  -- The owner's edit form keeps working for a Google university, and may name the method only
  -- once the university has a Workspace domain.
  perform pg_temp.nz_edit('public.nz_owner_update_institution(text,uuid,text,text,text,text[],text[],text,boolean)',
    $a$or n.login_method not in ('microsoft', 'password') then$a$,
    $b$or n.login_method not in ('microsoft', 'password', 'google')
     or (n.login_method = 'google' and n.google_domains = '{}') then$b$);
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$'ms_domains', i.ms_domains,$a$,
    $b$'ms_domains', i.ms_domains, 'google_domains', i.google_domains, 'google_auto_enroll', i.google_auto_enroll,$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

-- 6. The two Google entry points. Only the sign-in function calls them, after it verified the token;
--    p_domain is the token's `hd` claim.
create function public.nz_login_google(
  p_email text, p_domain text, p_device jsonb default '{}'::jsonb, p_name text default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  i nazaha.institutions;
  v_email text := lower(trim(coalesce(p_email, '')));
begin
  if v_email !~ '^[^@\s]{1,64}@[a-z0-9.-]{3,190}$' then
    raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
  end if;
  select * into i from nazaha.institutions where id = nazaha.google_institution(p_domain, v_email);
  if not found then
    raise exception using message = nazaha.google_refusal(p_domain, 'NZ_NOT_ENROLLED'), errcode = '28000';
  end if;
  return nazaha.external_login(i, v_email, p_device, p_name, i.google_auto_enroll, 'google');
end $function$;
revoke all on function public.nz_login_google(text, text, jsonb, text) from public, anon, authenticated;
grant execute on function public.nz_login_google(text, text, jsonb, text) to service_role;

create function public.nz_panel_login_google(p_email text, p_domain text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  i nazaha.institutions;
  v_email text := lower(trim(coalesce(p_email, '')));
begin
  select * into i from nazaha.institutions where id = nazaha.google_institution(p_domain, v_email);
  if not found then
    raise exception using message = nazaha.google_refusal(p_domain, 'NZ_NOT_ADMIN'), errcode = '28000';
  end if;
  return nazaha.external_panel_login(i, v_email, p_device);
end $function$;
revoke all on function public.nz_panel_login_google(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.nz_panel_login_google(text, text, jsonb) to service_role;

-- 7. An id_token of any provider is accepted once. nz_ms_token_once and its table stay as they are for
--    the Microsoft function already deployed.
create table nazaha.id_tokens_used (
  token_hash text primary key check (token_hash ~ '^[0-9a-f]{64}$'),
  at timestamptz not null default now()
);
alter table nazaha.id_tokens_used enable row level security;
create index id_tokens_used_at_idx on nazaha.id_tokens_used(at);

create function public.nz_id_token_once(p_hash text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then return false; end if;
  -- Tokens live for about an hour; a day of history is more than enough.
  delete from nazaha.id_tokens_used where ctid = any (array(
    select ctid from nazaha.id_tokens_used where at < now() - interval '1 day' limit 200));
  insert into nazaha.id_tokens_used(token_hash) values (p_hash) on conflict do nothing;
  get diagnostics n = row_count;
  return n = 1;
end $$;
revoke all on function public.nz_id_token_once(text) from public, anon, authenticated;
grant execute on function public.nz_id_token_once(text) to service_role;

-- 8. The owner sets a university's Workspace domains. Listing one makes Google its way in; clearing
--    them hands a Google university back to the Nazaha password.
create function public.nz_owner_set_google_domains(
  p_token text, p_institution uuid, p_domains text[], p_auto_enroll boolean default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_owner text; o nazaha.institutions; n nazaha.institutions;
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into o from nazaha.institutions where id = p_institution for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if o.code = 'demo' then raise exception 'NZ_DEMO_READONLY' using errcode = '42501'; end if;

  n := o;
  n.google_domains := nazaha.clean_list(p_domains);
  n.google_auto_enroll := coalesce(p_auto_enroll, o.google_auto_enroll);
  n.login_method := case when n.google_domains <> '{}' then 'google'
                         when o.login_method = 'google' then 'password'
                         else o.login_method end;
  update nazaha.institutions
  set google_domains = n.google_domains, google_auto_enroll = n.google_auto_enroll, login_method = n.login_method
  where id = o.id;
  insert into nazaha.events(type, detail, source)
  values ('institution_updated', jsonb_build_object('institution', o.id, 'code', o.code, 'by', v_owner,
    'changed', jsonb_build_object(
      'google_domains', jsonb_build_array(o.google_domains, n.google_domains),
      'google_auto_enroll', jsonb_build_array(o.google_auto_enroll, n.google_auto_enroll),
      'login_method', jsonb_build_array(o.login_method, n.login_method))), 'owner');
  return jsonb_build_object('id', n.id, 'code', n.code, 'google_domains', n.google_domains,
    'google_auto_enroll', n.google_auto_enroll, 'login_method', n.login_method);
end $function$;
revoke all on function public.nz_owner_set_google_domains(text, uuid, text[], boolean) from public;
grant execute on function public.nz_owner_set_google_domains(text, uuid, text[], boolean) to anon, authenticated;

-- The OAuth client ids the app signs in with. They are public values; an installed app has no secret.
create function public.nz_owner_set_google_clients(
  p_token text, p_enabled boolean, p_ios_client_id text default null, p_android_client_id text default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_owner text;
  v_ios text := nullif(trim(coalesce(p_ios_client_id, '')), '');
  v_android text := nullif(trim(coalesce(p_android_client_id, '')), '');
  v_value jsonb;
begin
  v_owner := nazaha.owner_auth(p_token);
  if coalesce(v_ios, v_android) is null and coalesce(p_enabled, false)
     or exists (select 1 from unnest(array[v_ios, v_android]) c
                where c is not null and c !~ '^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$') then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  v_value := jsonb_strip_nulls(jsonb_build_object(
    'enabled', coalesce(p_enabled, false), 'ios_client_id', v_ios, 'android_client_id', v_android));
  insert into nazaha.app_config(key, value) values ('google', v_value)
  on conflict (key) do update set value = excluded.value, updated_at = now();
  insert into nazaha.events(type, detail, source)
  values ('google_sign_in_set', jsonb_build_object('by', v_owner, 'value', v_value), 'owner');
  return v_value;
end $function$;
revoke all on function public.nz_owner_set_google_clients(text, boolean, text, text) from public;
grant execute on function public.nz_owner_set_google_clients(text, boolean, text, text) to anon, authenticated;
