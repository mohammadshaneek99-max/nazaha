-- Puts back what 042_security.sql changed (definitions as of 041).
drop function if exists public.nz_ms_token_once(text);
drop table if exists nazaha.ms_tokens_used;
CREATE OR REPLACE FUNCTION public.nz_demo_login(p_role text, p_device jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_inst uuid; v_acc uuid; v_n text; v_num text;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null or p_role is null or p_role not in ('student', 'proctor') then
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  perform nazaha.purge_demo();
  if (select count(*) from nazaha.accounts where is_demo and faculty is distinct from 'بوت' and created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'NZ_RATE');
  end if;
  v_n := nazaha.random_digits(4);
  if p_role = 'student' then
    loop
      v_num := '9' || nazaha.random_digits(6);
      exit when not exists (select 1 from nazaha.accounts where institution_id = v_inst and university_number = v_num);
    end loop;
  end if;
  insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, is_demo)
  values (v_inst, p_role, v_num,
          case when p_role = 'student' then 'طالب تجريبي ' else 'دكتور تجريبي ' end || v_n, 'تجربة', true)
  returning id into v_acc;
  return nazaha.issue_login(v_acc, p_device);
end $function$
;

CREATE OR REPLACE FUNCTION public.nz_demo_admin_login(p_device jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_inst uuid; v_acc uuid; v_res jsonb;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null then return jsonb_build_object('error', 'NZ_BAD_LOGIN'); end if;
  if (select count(*) from nazaha.accounts where is_demo and faculty is distinct from 'بوت' and created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'NZ_RATE');
  end if;
  insert into nazaha.accounts(institution_id, role, full_name, faculty, is_demo)
  values (v_inst, 'admin', 'مدير تجريبي ' || nazaha.random_digits(4), 'تجربة', true) returning id into v_acc;
  insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (v_acc, extensions.gen_random_bytes(20), true, 0);
  v_res := nazaha.issue_login(v_acc, coalesce(p_device, '{}'::jsonb));
  update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(v_res->>'token');
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.nz_verify_record(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s nazaha.sessions; v_code text := upper(regexp_replace(coalesce(p_code,''), '[^0-9A-Fa-f]', '', 'g'));
begin
  if length(v_code) <> 12 then return jsonb_build_object('valid', false); end if;
  select * into s from nazaha.sessions where verify_code = v_code;
  if not found then return jsonb_build_object('valid', false); end if;
  return jsonb_build_object('valid', true,
    'institution', (select name from nazaha.institutions where id = s.institution_id),
    'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
    'started_at', s.started_at, 'ended_at', coalesce(s.ended_at, s.ends_at),
    'proctor', (select full_name from nazaha.accounts where id = s.opened_by),
    'students', (select count(*) from nazaha.session_students where session_id = s.id),
    'violations', (select count(*) from nazaha.session_students where session_id = s.id and violation),
    'excused', (select count(*) from nazaha.session_students where session_id = s.id and excused),
    'appeals', (select count(*) from nazaha.appeals where session_id = s.id),
    'last_change', (select max(at) from nazaha.events where session_id = s.id));
end $function$
;

CREATE OR REPLACE FUNCTION public.nz_login_route(p_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_domain text := split_part(v_email, '@', 2);
  i nazaha.institutions;
  u nazaha.university_domains;
begin
  if v_email !~ '^[^@\s]{1,64}@[a-z0-9.-]{3,190}$' then
    raise exception 'NZ_BAD_EMAIL' using errcode = '22023';
  end if;

  select * into i from nazaha.institutions
  where v_domain = any(ms_domains)
     or v_domain = lower(email_domain)
     or v_domain like '%.' || lower(email_domain)
  order by length(email_domain) desc nulls last
  limit 1;
  if found then
    return jsonb_build_object(
      'status', 'joined',
      'institution', i.code,
      'name', i.name,
      'method', i.login_method,
      'tenant', i.ms_tenant_ids[1]);
  end if;

  select * into u from nazaha.university_domains
  where v_domain = domain or v_domain like '%.' || domain
  order by length(domain) desc
  limit 1;
  if found then
    return jsonb_build_object('status', 'not_joined', 'name', u.name, 'country', u.country);
  end if;
  return jsonb_build_object('status', 'unknown');
end $function$
;

drop function if exists nazaha.demo_open();
