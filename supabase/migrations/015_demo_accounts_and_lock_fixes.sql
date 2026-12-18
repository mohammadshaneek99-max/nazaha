-- 015:
--  1) التجربة السريعة: كل كبسة بتعمل حساب تجريبي جديد، فالمجرّبين (ومراجعي المتاجر) ما بيطردوا بعض.
--     حد أعلى 300 حساب تجريبي باليوم، والحسابات الأقدم من يومين بتنمسح.
--  2) الطالب الممسوح بجلسة «تحضير» ما بيقدر يسجّل دخول من جهاز ثاني (كان ممنوع بس والامتحان جاري)،
--     فما بيضل جواله الأول مقفول ومقطوع عن السيرفر.
--  3) إنذار «القفل غير مفعّل» بينشال لحاله أول ما الجوال يبلّغ إنه مقفول فعلاً.

alter table nazaha.accounts add column if not exists is_demo boolean not null default false;

create or replace function public.nz_demo_login(p_role text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_inst uuid; v_acc uuid; v_n text; v_num text;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null or p_role is null or p_role not in ('student', 'proctor') then
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  begin
    delete from nazaha.accounts where is_demo and created_at < now() - interval '2 days';
  exception when others then null;
  end;
  if (select count(*) from nazaha.accounts where is_demo and created_at > now() - interval '1 day') >= 300 then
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
end $$;
revoke all on function public.nz_demo_login(text, jsonb) from public, anon, authenticated;
grant execute on function public.nz_demo_login(text, jsonb) to anon, authenticated, service_role;

create or replace function nazaha.issue_login(p_account_id uuid, p_device jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $function$
declare
  a nazaha.accounts;
  inst nazaha.institutions;
  v_platform text := coalesce(nullif(p_device->>'platform',''), 'other');
  v_device nazaha.devices;
  v_token text := nazaha.new_token();
  v_ttl interval;
begin
  select * into a from nazaha.accounts where id = p_account_id;
  select * into inst from nazaha.institutions where id = a.institution_id;
  if v_platform not in ('android','ios','web','other') then v_platform := 'other'; end if;
  if a.role = 'student' then
    perform nazaha.expire_sessions();
    if exists (select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
      where ss.account_id = a.id and ss.state not in ('finished','no_device')
        and ((s.status = 'running' and s.ends_at > now()) or s.status = 'preparing')) then
      raise exception 'NZ_IN_EXAM' using errcode = '55000';
    end if;
    update nazaha.devices set revoked_at = now(), revoked_reason = 'new_login' where account_id = a.id and revoked_at is null;
    update nazaha.auth_sessions set revoked_at = now() where account_id = a.id and revoked_at is null;
    v_ttl := interval '30 days';
  elsif a.role = 'proctor' then
    v_ttl := interval '14 days';
  else
    v_ttl := interval '12 hours';
  end if;
  insert into nazaha.devices(account_id, platform, model, app_version, qr_secret, last_seen_at)
  values (a.id, v_platform, left(p_device->>'model', 120), left(p_device->>'app_version', 40),
          encode(extensions.gen_random_bytes(32), 'hex'), now())
  returning * into v_device;
  insert into nazaha.auth_sessions(token_hash, account_id, device_id, expires_at)
  values (nazaha.hash_token(v_token), a.id, v_device.id, now() + v_ttl);
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (a.id, a.id, 'login', jsonb_build_object('platform', v_platform, 'model', v_device.model), 'system');
  return jsonb_build_object('token', v_token,
    'account', jsonb_build_object('id', a.id, 'role', a.role, 'full_name', a.full_name,
      'university_number', a.university_number, 'faculty', a.faculty, 'email', a.email),
    'institution', jsonb_build_object('id', inst.id, 'code', inst.code, 'name', inst.name),
    'device', jsonb_build_object('id', v_device.id, 'qr_secret', v_device.qr_secret));
end $function$;
revoke all on function nazaha.issue_login(uuid, jsonb) from public, anon, authenticated;

create or replace function public.nz_student_state(p_token text, p_battery integer default null, p_status text default null, p_locked boolean default false, p_screen_on boolean default true)
returns jsonb language plpgsql security definer set search_path to '' as $function$
declare
  c nazaha.ctx;
  ss nazaha.session_students;
  s nazaha.sessions;
  v_relock boolean := false;
begin
  c := nazaha.auth(p_token, array['student']);
  perform nazaha.expire_sessions();
  select x.* into ss from nazaha.session_students x
  join nazaha.sessions y on y.id = x.session_id
  where x.account_id = c.account_id
    and (y.status in ('preparing','running') or y.ended_at > now() - interval '2 minutes')
    and y.created_at > now() - interval '14 hours'
  order by y.created_at desc limit 1;
  if not found then
    return jsonb_build_object('server_now', now(), 'session', null);
  end if;
  select * into s from nazaha.sessions where id = ss.session_id;
  if s.status <> 'ended' and ss.state <> 'no_device' then
    update nazaha.session_students set
      last_heartbeat_at = now(),
      last_battery = coalesce(case when p_battery between 0 and 100 then p_battery end, last_battery),
      last_status = left(p_status, 40),
      locked = coalesce(p_locked, false),
      screen_on = p_screen_on,
      device_id = coalesce(c.device_id, device_id),
      state = case when state = 'powered_off' then 'checked_in' else state end,
      relock_requested = case when coalesce(p_locked,false) then false else relock_requested end,
      alert = case when coalesce(p_locked,false) and alert = 'not_locked' then null else alert end
    where session_id = ss.session_id and account_id = c.account_id
    returning * into ss;
    v_relock := ss.relock_requested;
  end if;
  return jsonb_build_object(
    'server_now', now(),
    'session', jsonb_build_object(
      'id', s.id, 'status', s.status, 'course_name', s.course_name, 'hall_name', s.hall_name,
      'duration_min', s.duration_min, 'started_at', s.started_at, 'ends_at', s.ends_at,
      'ble_code', s.ble_code),
    'me', jsonb_build_object(
      'seat', ss.seat, 'ble_id', ss.ble_id, 'state', ss.state,
      'status', nazaha.student_status(ss, s), 'relock', v_relock,
      'power_approved', ss.state = 'powered_off'));
end $function$;
