-- One Microsoft button for every joined university. The university is taken from the tenant in the
-- verified token, and the address must be on a domain that same university owns. No two universities
-- can hold the same tenant or an overlapping domain, so an account of one can never land in another.
-- The owner edits a university (country, domains, tenants, sign-in method) from the panel.
-- Rollback: supabase/rollback/044_any_university_microsoft.sql

-- 1. Country, from the markets Nazaha is sold in.
alter table nazaha.institutions add column country text
  constraint institutions_country_check check (country in ('JO', 'SA', 'AE', 'EG'));
update nazaha.institutions set country = 'JO' where code = 'hu';

-- 2. What a university may claim as a mail domain. Shared suffixes and public mail are refused:
--    owning "edu.jo" or "onmicrosoft.com" would cover the accounts of every other university.
create function nazaha.mail_domain_ok(p_domain text) returns boolean
language sql immutable set search_path = '' as $$
  select p_domain is not null and length(p_domain) <= 190
     and p_domain ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'
     and p_domain not in (
       'onmicrosoft.com', 'outlook.com', 'hotmail.com', 'live.com', 'msn.com', 'gmail.com', 'yahoo.com', 'icloud.com',
       'edu.jo', 'ac.jo', 'com.jo', 'org.jo', 'gov.jo', 'edu.sa', 'com.sa', 'org.sa', 'gov.sa',
       'ac.ae', 'edu.ae', 'co.ae', 'gov.ae', 'edu.eg', 'eun.eg', 'com.eg', 'org.eg', 'gov.eg')
$$;
revoke all on function nazaha.mail_domain_ok(text) from public;

-- The main domain covers its subdomains (std.hu.edu.jo); extra Microsoft domains match exactly.
create function nazaha.owns_mail_domain(i nazaha.institutions, p_domain text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(p_domain = any(i.ms_domains), false)
      or coalesce(p_domain = i.email_domain or right(p_domain, length(i.email_domain) + 1) = '.' || i.email_domain, false)
$$;
revoke all on function nazaha.owns_mail_domain(nazaha.institutions, text) from public;

-- Trims, lowercases and de-duplicates a list typed by the owner, keeping its order.
create function nazaha.clean_list(p_items text[]) returns text[]
language sql immutable set search_path = '' as $$
  select coalesce(array_agg(v order by n), '{}'::text[])
  from (select lower(trim(x)) as v, min(o) as n from unnest(p_items) with ordinality t(x, o)
        where trim(coalesce(x, '')) <> '' group by 1) q
$$;
revoke all on function nazaha.clean_list(text[]) from public;

-- 3. Tenants and domains are checked on every write, whoever makes it. Writes are serialised so two
--    universities saved at the same moment cannot both pass.
create function nazaha.tg_institution_identity() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (new.email_domain is not null and not nazaha.mail_domain_ok(new.email_domain))
     or exists (select 1 from unnest(new.ms_domains) d where not nazaha.mail_domain_ok(d))
     or exists (select 1 from unnest(new.ms_tenant_ids) t
                where t is null or t !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                   -- Microsoft's tenant for personal accounts: anyone can create one.
                   or t = '9188040d-6c67-4c5b-b112-36a304b66dad')
     or (select count(*) <> count(distinct t) from unnest(new.ms_tenant_ids) t)
     or (select count(*) <> count(distinct d) from unnest(new.ms_domains) d) then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('nazaha.institution_identity'));
  if exists (select 1 from nazaha.institutions o where o.id <> new.id and o.ms_tenant_ids && new.ms_tenant_ids) then
    raise exception 'NZ_TENANT_TAKEN' using errcode = '23505';
  end if;
  if exists (
    select 1 from nazaha.institutions o
    where o.id <> new.id
      and (exists (select 1 from unnest(new.ms_domains || new.email_domain) d where nazaha.owns_mail_domain(o, d))
        or exists (select 1 from unnest(o.ms_domains || o.email_domain) d where nazaha.owns_mail_domain(new, d)))) then
    raise exception 'NZ_DOMAIN_TAKEN' using errcode = '23505';
  end if;
  return new;
end $$;
revoke all on function nazaha.tg_institution_identity() from public;

create trigger institution_identity
before insert or update of email_domain, ms_domains, ms_tenant_ids on nazaha.institutions
for each row execute function nazaha.tg_institution_identity();

-- Runs the check over the universities already there, so the migration stops if they overlap.
update nazaha.institutions set email_domain = email_domain;

-- 4. The university of a Microsoft account: the one that owns the token's tenant, and only when the
--    address is on a domain that same university owns. A guest in a tenant keeps a foreign address.
create function nazaha.ms_institution(p_tenant text, p_email text) returns uuid
language sql stable set search_path = '' as $$
  select i.id from nazaha.institutions i
  where lower(coalesce(p_tenant, '')) = any(i.ms_tenant_ids)
    and nazaha.owns_mail_domain(i, split_part(lower(trim(coalesce(p_email, ''))), '@', 2))
$$;
revoke all on function nazaha.ms_institution(text, text) from public;

-- Why ms_institution found nothing: nobody joined with this tenant or this domain, or the two
-- belong to different universities (p_mismatch, the caller's own refusal).
create function nazaha.ms_refusal(p_tenant text, p_email text, p_mismatch text) returns text
language sql stable set search_path = '' as $$
  select case when exists (select 1 from nazaha.institutions i where lower(coalesce(p_tenant, '')) = any(i.ms_tenant_ids))
               and exists (select 1 from nazaha.institutions i
                           where nazaha.owns_mail_domain(i, split_part(lower(trim(coalesce(p_email, ''))), '@', 2)))
              then p_mismatch else 'NZ_UNIVERSITY_NOT_JOINED' end
$$;
revoke all on function nazaha.ms_refusal(text, text, text) from public;

-- 5. The three Microsoft entry points resolve the university the same way. Written as edits so the
--    rest of each function stays as it is; the helper lives in pg_temp and is gone with the session.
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
  perform pg_temp.nz_edit('public.nz_login_external(text,jsonb,text,text)',
    $a$  select * into i from nazaha.institutions where lower(p_tenant) = any(ms_tenant_ids) limit 1;
  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  if not (v_domain = any(i.ms_domains)
          or (i.email_domain is not null
              and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
  end if;
$a$,
    $b$  select * into i from nazaha.institutions where id = nazaha.ms_institution(p_tenant, v_email);
  if not found then
    raise exception using message = nazaha.ms_refusal(p_tenant, v_email, 'NZ_NOT_ENROLLED'), errcode = '28000';
  end if;
$b$);
  perform pg_temp.nz_edit('public.nz_panel_login_external(text,text,jsonb)',
    $a$  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  if not (split_part(v_email,'@',2) = any(i.ms_domains) or (i.email_domain is not null
       and (split_part(v_email,'@',2) = lower(i.email_domain) or split_part(v_email,'@',2) like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_ADMIN' using errcode = '28000';
  end if;
$a$,
    $b$  select * into i from nazaha.institutions where id = nazaha.ms_institution(p_tenant, v_email);
  if not found then
    raise exception using message = nazaha.ms_refusal(p_tenant, v_email, 'NZ_NOT_ADMIN'), errcode = '28000';
  end if;
$b$);
  perform pg_temp.nz_edit('public.nz_owner_issue(text,text,text,text)',
    $a$  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found or not (v_domain = any(i.ms_domains) or (i.email_domain is not null
       and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
$a$,
    $b$  if nazaha.ms_institution(p_tenant, v_mail) is null then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
$b$);
  -- The panel fills its edit form from the overview.
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$'email_domain', i.email_domain, 'created_at', i.created_at,$a$,
    $b$'email_domain', i.email_domain, 'created_at', i.created_at,
        'country', i.country, 'login_method', i.login_method, 'ms_tenant_ids', i.ms_tenant_ids, 'ms_domains', i.ms_domains,$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

-- 6. Adding a university takes its country. The old six-argument form is replaced, not overloaded:
--    two candidates would make calls by name ambiguous.
drop function public.nz_owner_create_institution(text, text, text, text, text, boolean);

create function public.nz_owner_create_institution(
  p_token text, p_code text, p_name text, p_email_domain text default null, p_ms_tenant text default null,
  p_auto_enroll boolean default true, p_country text default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_owner text; v_id uuid;
  v_code text := lower(trim(coalesce(p_code, '')));
  v_name text := left(trim(coalesce(p_name, '')), 120);
  v_domain text := nullif(lower(trim(coalesce(p_email_domain, ''))), '');
  v_tenants text[] := nazaha.clean_list(array[p_ms_tenant]);
  v_country text := nullif(upper(trim(coalesce(p_country, ''))), '');
begin
  v_owner := nazaha.owner_auth(p_token);
  if v_code !~ '^[a-z][a-z0-9-]{1,19}$' or length(v_name) < 3
     or (v_country is not null and v_country not in ('JO', 'SA', 'AE', 'EG')) then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  if exists (select 1 from nazaha.institutions where code = v_code) then
    raise exception 'NZ_CODE_TAKEN' using errcode = '23505';
  end if;
  insert into nazaha.institutions(code, name, country, email_domain, ms_tenant_ids, ms_auto_enroll, login_method)
  values (v_code, v_name, v_country, v_domain, v_tenants, coalesce(p_auto_enroll, true),
          case when v_tenants = '{}' then 'password' else 'microsoft' end)
  returning id into v_id;
  insert into nazaha.events(type, detail, source)
  values ('institution_created', jsonb_build_object('code', v_code, 'by', v_owner), 'system');
  return jsonb_build_object('id', v_id);
end $function$;
revoke all on function public.nz_owner_create_institution(text, text, text, text, text, boolean, text) from public;
grant execute on function public.nz_owner_create_institution(text, text, text, text, text, boolean, text) to anon, authenticated;

-- 7. Editing a university. NULL leaves a field as it is; '' or '{}' clears it.
create function public.nz_owner_update_institution(
  p_token text, p_institution uuid, p_name text default null, p_country text default null,
  p_email_domain text default null, p_ms_domains text[] default null, p_ms_tenants text[] default null,
  p_login_method text default null, p_auto_enroll boolean default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_owner text; o nazaha.institutions; n nazaha.institutions; v_changed jsonb;
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into o from nazaha.institutions where id = p_institution for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if o.code = 'demo' then raise exception 'NZ_DEMO_READONLY' using errcode = '42501'; end if;

  n := o;
  n.name := coalesce(left(trim(p_name), 120), o.name);
  n.country := coalesce(upper(trim(p_country)), o.country);
  n.email_domain := case when p_email_domain is null then o.email_domain else nullif(lower(trim(p_email_domain)), '') end;
  n.ms_domains := case when p_ms_domains is null then o.ms_domains else nazaha.clean_list(p_ms_domains) end;
  n.ms_tenant_ids := case when p_ms_tenants is null then o.ms_tenant_ids else nazaha.clean_list(p_ms_tenants) end;
  n.login_method := coalesce(lower(trim(p_login_method)), o.login_method);
  n.ms_auto_enroll := coalesce(p_auto_enroll, o.ms_auto_enroll);

  if length(n.name) < 3 or n.country not in ('JO', 'SA', 'AE', 'EG') or n.login_method not in ('microsoft', 'password') then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  -- Without a tenant and a domain nobody of this university could pass the Microsoft button.
  if n.login_method = 'microsoft' and (n.ms_tenant_ids = '{}' or (n.email_domain is null and n.ms_domains = '{}')) then
    raise exception 'NZ_MS_INCOMPLETE' using errcode = '22023';
  end if;

  select coalesce(jsonb_object_agg(k.key, jsonb_build_array(k.value, w.value)), '{}'::jsonb) into v_changed
  from jsonb_each(to_jsonb(o)) k join jsonb_each(to_jsonb(n)) w using (key)
  where k.value is distinct from w.value;
  if v_changed <> '{}'::jsonb then
    update nazaha.institutions
    set name = n.name, country = n.country, email_domain = n.email_domain, ms_domains = n.ms_domains,
        ms_tenant_ids = n.ms_tenant_ids, login_method = n.login_method, ms_auto_enroll = n.ms_auto_enroll
    where id = o.id;
    insert into nazaha.events(type, detail, source)
    values ('institution_updated', jsonb_build_object('institution', o.id, 'code', o.code, 'by', v_owner, 'changed', v_changed), 'owner');
  end if;
  return jsonb_build_object('id', n.id, 'code', n.code, 'name', n.name, 'country', n.country,
    'email_domain', n.email_domain, 'ms_domains', n.ms_domains, 'ms_tenant_ids', n.ms_tenant_ids,
    'login_method', n.login_method, 'auto_enroll', n.ms_auto_enroll);
end $function$;
revoke all on function public.nz_owner_update_institution(text, uuid, text, text, text, text[], text[], text, boolean) from public;
grant execute on function public.nz_owner_update_institution(text, uuid, text, text, text, text[], text[], text, boolean) to anon, authenticated;

-- 8. What the owner sees while typing a domain: whether it can be claimed, who holds it, and the
--    university it is known for. The Edge Function calls this before it asks Microsoft for the tenant.
create function public.nz_owner_check_domain(p_token text, p_domain text)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare v_domain text := lower(trim(coalesce(p_domain, ''))); i nazaha.institutions; u nazaha.university_domains;
begin
  perform nazaha.owner_auth(p_token);
  if not nazaha.mail_domain_ok(v_domain) then
    return jsonb_build_object('domain', v_domain, 'valid', false);
  end if;
  select * into i from nazaha.institutions q
  where nazaha.owns_mail_domain(q, v_domain)
     or exists (select 1 from unnest(q.ms_domains || q.email_domain) d where right(d, length(v_domain) + 1) = '.' || v_domain)
  limit 1;
  select * into u from nazaha.university_domains
  where v_domain = domain or right(v_domain, length(domain) + 1) = '.' || domain
  order by length(domain) desc limit 1;
  return jsonb_build_object('domain', v_domain, 'valid', true,
    'taken_by', case when i.id is null then null else jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name) end,
    'listed', case when u.domain is null then null else jsonb_build_object('name', u.name, 'country', u.country) end);
end $function$;
revoke all on function public.nz_owner_check_domain(text, text) from public;
grant execute on function public.nz_owner_check_domain(text, text) to anon, authenticated, service_role;
