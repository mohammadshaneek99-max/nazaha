-- Security review of 24-12: the trial sign-in follows its switch, a Microsoft token works once,
-- the verification page stops naming the proctor, and the sign-in route is rate limited.
-- Rollback: supabase/rollback/042_security.sql

-- 1. Trial accounts only while the owner has the trial button switched on.
create or replace function nazaha.demo_open() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select (value->>'enabled')::boolean from nazaha.app_config where key = 'demo_button'), false)
$$;
revoke all on function nazaha.demo_open() from public;

create or replace function public.nz_demo_login(p_role text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare v_inst uuid; v_acc uuid; v_n text; v_num text;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null or not nazaha.demo_open() or p_role is null or p_role not in ('student', 'proctor') then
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
end $function$;

create or replace function public.nz_demo_admin_login(p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare v_inst uuid; v_acc uuid; v_res jsonb;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null or not nazaha.demo_open() then return jsonb_build_object('error', 'NZ_BAD_LOGIN'); end if;
  if (select count(*) from nazaha.accounts where is_demo and faculty is distinct from 'بوت' and created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'NZ_RATE');
  end if;
  insert into nazaha.accounts(institution_id, role, full_name, faculty, is_demo)
  values (v_inst, 'admin', 'مدير تجريبي ' || nazaha.random_digits(4), 'تجربة', true) returning id into v_acc;
  insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (v_acc, extensions.gen_random_bytes(20), true, 0);
  v_res := nazaha.issue_login(v_acc, coalesce(p_device, '{}'::jsonb));
  update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(v_res->>'token');
  return v_res;
end $function$;

-- 2. A Microsoft id_token is accepted once. The sign-in function stores its hash here before it logs anyone in.
create table if not exists nazaha.ms_tokens_used (
  token_hash text primary key check (token_hash ~ '^[0-9a-f]{64}$'),
  at timestamptz not null default now()
);
alter table nazaha.ms_tokens_used enable row level security;
create index if not exists ms_tokens_used_at_idx on nazaha.ms_tokens_used(at);

create or replace function public.nz_ms_token_once(p_hash text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then return false; end if;
  -- Tokens live for about an hour; a day of history is more than enough.
  delete from nazaha.ms_tokens_used where ctid = any (array(
    select ctid from nazaha.ms_tokens_used where at < now() - interval '1 day' limit 200));
  insert into nazaha.ms_tokens_used(token_hash) values (p_hash) on conflict do nothing;
  get diagnostics n = row_count;
  return n = 1;
end $$;
revoke all on function public.nz_ms_token_once(text) from public, anon, authenticated;
grant execute on function public.nz_ms_token_once(text) to service_role;

-- 3. Helper left over from migration 025; it rewrites function bodies and nothing calls it.
drop function if exists nazaha._patch(regprocedure, text, text);

-- 4. The public verification page shows the record, not who was proctoring.
create or replace function public.nz_verify_record(p_code text)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare s nazaha.sessions; v_code text := upper(regexp_replace(coalesce(p_code,''), '[^0-9A-Fa-f]', '', 'g'));
begin
  if length(v_code) <> 12 then return jsonb_build_object('valid', false); end if;
  select * into s from nazaha.sessions where verify_code = v_code;
  if not found then return jsonb_build_object('valid', false); end if;
  return jsonb_build_object('valid', true,
    'institution', (select name from nazaha.institutions where id = s.institution_id),
    'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
    'started_at', s.started_at, 'ended_at', coalesce(s.ended_at, s.ends_at),
    'students', (select count(*) from nazaha.session_students where session_id = s.id),
    'violations', (select count(*) from nazaha.session_students where session_id = s.id and violation),
    'excused', (select count(*) from nazaha.session_students where session_id = s.id and excused),
    'appeals', (select count(*) from nazaha.appeals where session_id = s.id),
    'last_change', (select max(at) from nazaha.events where session_id = s.id));
end $function$;

-- 5. Sign-in route: 600 lookups per address in 15 minutes. A whole hall behind one campus address
--    stays far below that; a script walking through domains does not. Requests with no address
--    (server-side calls) are not counted. The email itself is not stored.
create or replace function public.nz_login_route(p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_domain text := split_part(v_email, '@', 2);
  v_ip text := nazaha.client_ip();
  i nazaha.institutions;
  u nazaha.university_domains;
begin
  if v_ip is not null and v_ip <> '' then
    if (select count(*) from nazaha.login_attempts
        where key = 'route' and ip = v_ip and at > now() - interval '15 minutes') >= 600 then
      raise exception 'NZ_RATE' using errcode = '54000';
    end if;
    perform nazaha.rate_log('route', true);
  end if;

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
end $function$;
