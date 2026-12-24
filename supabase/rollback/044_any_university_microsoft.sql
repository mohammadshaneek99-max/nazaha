-- Undoes 044_any_university_microsoft.sql: Microsoft sign-in resolves the university as before, the owner
-- edit functions, the tenant and domain check and the country column are removed.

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
    $a$  select * into i from nazaha.institutions where id = nazaha.ms_institution(p_tenant, v_email);
  if not found then
    raise exception using message = nazaha.ms_refusal(p_tenant, v_email, 'NZ_NOT_ENROLLED'), errcode = '28000';
  end if;
$a$,
    $b$  select * into i from nazaha.institutions where lower(p_tenant) = any(ms_tenant_ids) limit 1;
  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  if not (v_domain = any(i.ms_domains)
          or (i.email_domain is not null
              and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
  end if;
$b$);
  perform pg_temp.nz_edit('public.nz_panel_login_external(text,text,jsonb)',
    $a$  select * into i from nazaha.institutions where id = nazaha.ms_institution(p_tenant, v_email);
  if not found then
    raise exception using message = nazaha.ms_refusal(p_tenant, v_email, 'NZ_NOT_ADMIN'), errcode = '28000';
  end if;
$a$,
    $b$  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  if not (split_part(v_email,'@',2) = any(i.ms_domains) or (i.email_domain is not null
       and (split_part(v_email,'@',2) = lower(i.email_domain) or split_part(v_email,'@',2) like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_ADMIN' using errcode = '28000';
  end if;
$b$);
  perform pg_temp.nz_edit('public.nz_owner_issue(text,text,text,text)',
    $a$  if nazaha.ms_institution(p_tenant, v_mail) is null then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
$a$,
    $b$  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found or not (v_domain = any(i.ms_domains) or (i.email_domain is not null
       and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
$b$);
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$'email_domain', i.email_domain, 'created_at', i.created_at,
        'country', i.country, 'login_method', i.login_method, 'ms_tenant_ids', i.ms_tenant_ids, 'ms_domains', i.ms_domains,$a$,
    $b$'email_domain', i.email_domain, 'created_at', i.created_at,$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

drop function public.nz_owner_check_domain(text, text);
drop function public.nz_owner_update_institution(text, uuid, text, text, text, text[], text[], text, boolean);
drop function public.nz_owner_create_institution(text, text, text, text, text, boolean, text);

CREATE FUNCTION public.nz_owner_create_institution(p_token text, p_code text, p_name text, p_email_domain text DEFAULT NULL::text, p_ms_tenant text DEFAULT NULL::text, p_auto_enroll boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_email text; v_id uuid; v_code text := lower(trim(coalesce(p_code,''))); v_dom text := nullif(lower(trim(coalesce(p_email_domain,''))),'');
  v_tenant text := nullif(lower(trim(coalesce(p_ms_tenant,''))),'');
begin
  v_email := nazaha.owner_auth(p_token);
  if v_code !~ '^[a-z][a-z0-9-]{1,19}$' or length(trim(coalesce(p_name,''))) < 3 then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if v_dom is not null and v_dom !~ '^[a-z0-9-]+(\.[a-z0-9-]+)+$' then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if v_tenant is not null and v_tenant !~ '^[0-9a-f-]{36}$' then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if exists (select 1 from nazaha.institutions where code = v_code) then raise exception 'NZ_CODE_TAKEN' using errcode = '23505'; end if;
  if v_tenant is not null and exists (select 1 from nazaha.institutions where v_tenant = any(ms_tenant_ids)) then
    raise exception 'NZ_TENANT_TAKEN' using errcode = '23505';
  end if;
  insert into nazaha.institutions(code, name, email_domain, ms_tenant_ids, ms_domains, ms_auto_enroll, login_method)
  values (v_code, left(trim(p_name), 120), v_dom, case when v_tenant is null then '{}'::text[] else array[v_tenant] end, '{}'::text[], coalesce(p_auto_enroll, true), case when v_tenant is null then 'password' else 'microsoft' end)
  returning id into v_id;
  insert into nazaha.events(type, detail, source) values ('institution_created', jsonb_build_object('code', v_code, 'by', v_email), 'system');
  return jsonb_build_object('id', v_id);
end $function$;
revoke all on function public.nz_owner_create_institution(text, text, text, text, text, boolean) from public;
grant execute on function public.nz_owner_create_institution(text, text, text, text, text, boolean) to anon, authenticated;

drop trigger institution_identity on nazaha.institutions;
drop function nazaha.tg_institution_identity();
drop function nazaha.ms_refusal(text, text, text);
drop function nazaha.ms_institution(text, text);
drop function nazaha.clean_list(text[]);
drop function nazaha.owns_mail_domain(nazaha.institutions, text);
drop function nazaha.mail_domain_ok(text);
alter table nazaha.institutions drop column country;
