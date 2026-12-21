-- =====================================================================
-- 003: public API (public.nz_*)
-- Every function takes p_token and checks the caller's role before doing anything.
-- =====================================================================

-- ======================= Sign-in =======================

create or replace function public.nz_institutions()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name) order by name), '[]'::jsonb)
  from nazaha.institutions
$$;

create or replace function public.nz_login(
  p_institution text, p_identifier text, p_password text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_inst uuid;
  a nazaha.accounts;
  v_key text := lower(coalesce(p_institution,'')) || ':' || lower(trim(coalesce(p_identifier,'')));
begin
  perform nazaha.rate_check(v_key);
  select id into v_inst from nazaha.institutions where code = lower(p_institution);
  if v_inst is null then raise exception 'NZ_BAD_LOGIN' using errcode = '28000'; end if;

  select * into a from nazaha.accounts
  where institution_id = v_inst and deleted_at is null
    and (university_number = trim(p_identifier) or lower(email) = lower(trim(p_identifier)))
  limit 1;

  if not found or not a.active then
    perform nazaha.rate_log(v_key, false);
    raise exception 'NZ_BAD_LOGIN' using errcode = '28000';
  end if;
  if a.password_hash is null then
    raise exception 'NZ_NEEDS_ACTIVATION' using errcode = '28000';
  end if;
  if a.password_hash <> extensions.crypt(coalesce(p_password,''), a.password_hash) then
    perform nazaha.rate_log(v_key, false);
    raise exception 'NZ_BAD_LOGIN' using errcode = '28000';
  end if;
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);
end $$;

-- First-time activation: student number + institution-issued code + new password.
create or replace function public.nz_activate(
  p_institution text, p_number text, p_verify_code text, p_new_password text,
  p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_inst uuid;
  a nazaha.accounts;
  v_key text := 'act:' || lower(coalesce(p_institution,'')) || ':' || trim(coalesce(p_number,''));
begin
  perform nazaha.rate_check(v_key);
  if length(coalesce(p_new_password,'')) < 8 then
    raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023';
  end if;
  select id into v_inst from nazaha.institutions where code = lower(p_institution);
  select * into a from nazaha.accounts
  where institution_id = v_inst and university_number = trim(p_number)
    and role = 'student' and active and deleted_at is null;
  if not found or a.verify_code_hash is null
     or a.verify_code_hash <> extensions.crypt(trim(coalesce(p_verify_code,'')), a.verify_code_hash) then
    perform nazaha.rate_log(v_key, false);
    raise exception 'NZ_BAD_ACTIVATION' using errcode = '28000';
  end if;
  if a.password_hash is not null then
    raise exception 'NZ_ALREADY_ACTIVE' using errcode = '23505';
  end if;
  update nazaha.accounts
    set password_hash = extensions.crypt(p_new_password, extensions.gen_salt('bf', 10)), updated_at = now()
    where id = a.id;
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);
end $$;

-- External (Microsoft) sign-in; callable only by the edge function with the service key.
create or replace function public.nz_login_external(
  p_email text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  a nazaha.accounts;
  v_domain text := lower(split_part(coalesce(p_email,''), '@', 2));
begin
  select acc.* into a from nazaha.accounts acc
  join nazaha.institutions i on i.id = acc.institution_id
  where lower(acc.email) = lower(trim(p_email))
    and acc.active and acc.deleted_at is null
    and (i.email_domain is null or lower(i.email_domain) = v_domain)
  limit 1;
  if not found then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;
  return nazaha.issue_login(a.id, p_device);
end $$;

create or replace function public.nz_me(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; a nazaha.accounts; inst nazaha.institutions;
begin
  c := nazaha.auth(p_token);
  select * into a from nazaha.accounts where id = c.account_id;
  select * into inst from nazaha.institutions where id = a.institution_id;
  return jsonb_build_object(
    'account', jsonb_build_object('id', a.id, 'role', a.role, 'full_name', a.full_name,
      'university_number', a.university_number, 'faculty', a.faculty, 'email', a.email),
    'institution', jsonb_build_object('id', inst.id, 'code', inst.code, 'name', inst.name),
    'server_now', now());
end $$;

create or replace function public.nz_logout(p_token text)
returns void language sql security definer set search_path = '' as $$
  update nazaha.auth_sessions set revoked_at = now()
  where token_hash = nazaha.hash_token(p_token) and revoked_at is null;
$$;

create or replace function public.nz_change_password(p_token text, p_old text, p_new text)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_hash text;
begin
  c := nazaha.auth(p_token);
  if length(coalesce(p_new,'')) < 8 then raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023'; end if;
  select password_hash into v_hash from nazaha.accounts where id = c.account_id;
  if v_hash is null or v_hash <> extensions.crypt(coalesce(p_old,''), v_hash) then
    raise exception 'NZ_BAD_LOGIN' using errcode = '28000';
  end if;
  update nazaha.accounts set password_hash = extensions.crypt(p_new, extensions.gen_salt('bf', 10)),
    updated_at = now() where id = c.account_id;
end $$;

-- Account deletion (App Store requirement): revokes sign-in and erases credentials and devices.
-- Exam records stay with the institution, as the privacy policy states.
create or replace function public.nz_delete_account(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token);
  if exists (select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
             where ss.account_id = c.account_id and s.status = 'running' and s.ends_at > now()) then
    raise exception 'NZ_IN_EXAM' using errcode = '55000';
  end if;
  update nazaha.accounts set password_hash = null, deleted_at = now(), active = false, updated_at = now()
    where id = c.account_id;
  update nazaha.devices set revoked_at = now(), revoked_reason = 'account_deleted', qr_secret = encode(extensions.gen_random_bytes(32),'hex')
    where account_id = c.account_id and revoked_at is null;
  update nazaha.auth_sessions set revoked_at = now() where account_id = c.account_id and revoked_at is null;
  insert into nazaha.events(account_id, actor_id, type, source) values (c.account_id, c.account_id, 'account_deleted', 'system');
end $$;

-- ======================= Student =======================

-- Heartbeat and state, called every few seconds by the student device.
create or replace function public.nz_student_state(
  p_token text, p_battery int default null, p_status text default null,
  p_locked boolean default false, p_screen_on boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
      last_battery = coalesce(p_battery, last_battery),
      last_status = left(p_status, 40),
      locked = coalesce(p_locked, false),
      screen_on = p_screen_on,
      device_id = coalesce(c.device_id, device_id),
      state = case when state = 'powered_off' then 'checked_in' else state end,
      relock_requested = case when coalesce(p_locked,false) then false else relock_requested end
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
end $$;

-- Device events; may arrive late after connectivity returns, hence p_at.
create or replace function public.nz_student_event(
  p_token text, p_type text, p_detail jsonb default '{}'::jsonb,
  p_battery int default null, p_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c nazaha.ctx;
  ss nazaha.session_students;
  s nazaha.sessions;
  v_at timestamptz := case when p_at between now() - interval '6 hours' and now() + interval '1 minute'
                           then p_at else now() end;
begin
  c := nazaha.auth(p_token, array['student']);
  if p_type not in ('exit_attempt','power_request','power_cancel','shutdown','boot_locked',
                    'boot_unlocked','screen_off','screen_on','lock_started','lock_failed','lock_ended',
                    'permission_missing') then
    raise exception 'NZ_BAD_EVENT' using errcode = '22023';
  end if;

  select x.* into ss from nazaha.session_students x
  join nazaha.sessions y on y.id = x.session_id
  where x.account_id = c.account_id and y.created_at > now() - interval '14 hours'
    and (y.status <> 'ended' or y.ended_at > v_at)
  order by y.created_at desc limit 1;

  if found then
    select * into s from nazaha.sessions where id = ss.session_id;
  end if;

  insert into nazaha.events(session_id, account_id, actor_id, type, detail, battery, source, at)
  values (ss.session_id, c.account_id, c.account_id, p_type, coalesce(p_detail,'{}'::jsonb), p_battery, 'device', v_at);

  if ss.session_id is null or s.status = 'ended' then
    return jsonb_build_object('ok', true);
  end if;

  update nazaha.session_students set
    alert = case
      when s.status = 'running' and p_type = 'exit_attempt' then 'exit_attempt'
      when s.status = 'running' and p_type = 'boot_unlocked' then 'unlocked_boot'
      when s.status = 'running' and p_type = 'lock_failed' then 'not_locked'
      when s.status = 'running' and p_type = 'shutdown' and state not in ('powered_off') then 'unexpected_shutdown'
      else alert end,
    alert_at = case when p_type in ('exit_attempt','boot_unlocked','lock_failed','shutdown') and s.status = 'running'
                    then v_at else alert_at end,
    state = case
      when p_type = 'power_request' and state = 'checked_in' then 'power_requested'
      when p_type = 'power_cancel' and state = 'power_requested' then 'checked_in'
      else state end,
    last_status = case when p_type in ('screen_off','screen_on','shutdown') then p_type else last_status end,
    last_battery = coalesce(p_battery, last_battery)
  where session_id = ss.session_id and account_id = c.account_id;

  return jsonb_build_object('ok', true);
end $$;

-- ======================= Proctor =======================

create or replace function public.nz_proctor_home(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  perform nazaha.expire_sessions();
  return jsonb_build_object(
    'server_now', now(),
    'exams', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'course_name', e.course_name, 'course_code', e.course_code,
        'hall_name', h.name, 'starts_at', e.starts_at, 'duration_min', e.duration_min,
        'mine', e.proctor_id = c.account_id) order by e.starts_at)
      from nazaha.exams e left join nazaha.halls h on h.id = e.hall_id
      where e.institution_id = c.institution_id
        and (e.proctor_id = c.account_id or e.proctor_id is null or c.role = 'admin')
        and e.starts_at between now() - interval '6 hours' and now() + interval '18 hours'
    ), '[]'::jsonb),
    'sessions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name,
        'status', s.status, 'ends_at', s.ends_at, 'join_code', s.join_code) order by s.created_at desc)
      from nazaha.sessions s
      join nazaha.session_proctors sp on sp.session_id = s.id and sp.account_id = c.account_id
      where s.status <> 'ended'
    ), '[]'::jsonb));
end $$;

create or replace function public.nz_session_open(
  p_token text, p_exam_id uuid default null, p_course text default null,
  p_hall text default null, p_duration_min int default 60)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c nazaha.ctx;
  e nazaha.exams;
  v_hall text := nullif(trim(p_hall), '');
  v_course text := nullif(trim(p_course), '');
  v_dur int := coalesce(p_duration_min, 60);
  v_id uuid;
  v_join text;
  v_ble int;
  i int := 0;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  perform nazaha.expire_sessions();

  if p_exam_id is not null then
    select * into e from nazaha.exams where id = p_exam_id and institution_id = c.institution_id;
    if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
    -- If the exam already has an open session, join it instead of opening another.
    select id into v_id from nazaha.sessions where exam_id = e.id and status <> 'ended' limit 1;
    if v_id is not null then
      insert into nazaha.session_proctors(session_id, account_id) values (v_id, c.account_id)
        on conflict do nothing;
      return jsonb_build_object('id', v_id, 'joined', true);
    end if;
    v_course := coalesce(v_course, e.course_name);
    v_hall := coalesce(v_hall, (select name from nazaha.halls where id = e.hall_id));
    v_dur := coalesce(p_duration_min, e.duration_min);
  end if;
  if v_dur not between 5 and 480 then raise exception 'NZ_BAD_DURATION' using errcode = '22023'; end if;

  loop
    i := i + 1;
    v_join := nazaha.random_digits(6);
    v_ble := 1 + floor(random() * 65534)::int;
    exit when not exists (select 1 from nazaha.sessions where status <> 'ended'
                          and (join_code = v_join or ble_code = v_ble));
    if i > 50 then raise exception 'NZ_TRY_AGAIN'; end if;
  end loop;

  insert into nazaha.sessions(institution_id, exam_id, opened_by, course_name, hall_name, duration_min, join_code, ble_code)
  values (c.institution_id, e.id, c.account_id, v_course, v_hall, v_dur, v_join, v_ble)
  returning id into v_id;
  insert into nazaha.session_proctors(session_id, account_id) values (v_id, c.account_id);
  insert into nazaha.events(session_id, actor_id, type, detail, source)
  values (v_id, c.account_id, 'session_opened', jsonb_build_object('course', v_course, 'hall', v_hall), 'proctor');
  return jsonb_build_object('id', v_id, 'joined', false);
end $$;

create or replace function public.nz_session_join(p_token text, p_join_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_id uuid;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  select id into v_id from nazaha.sessions
  where join_code = trim(p_join_code) and status <> 'ended' and institution_id = c.institution_id;
  if v_id is null then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.session_proctors(session_id, account_id) values (v_id, c.account_id) on conflict do nothing;
  insert into nazaha.events(session_id, actor_id, type, source) values (v_id, c.account_id, 'proctor_joined', 'proctor');
  return jsonb_build_object('id', v_id);
end $$;

-- Check-in by QR, or by student number + manual code.
create or replace function nazaha.do_checkin(c nazaha.ctx, s nazaha.sessions, p_device uuid, p_seat text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  a nazaha.accounts;
  ss nazaha.session_students;
  v_ble int;
  v_med text;
  v_other text;
begin
  select acc.* into a from nazaha.accounts acc
  join nazaha.devices d on d.account_id = acc.id
  where d.id = p_device and d.revoked_at is null;
  if not found or a.institution_id <> s.institution_id or a.role <> 'student' or not a.active then
    raise exception 'NZ_BAD_QR' using errcode = '22023';
  end if;

  -- Reject students already checked in to another running session.
  select coalesce(y.course_name, y.hall_name, 'جلسة أخرى') into v_other
  from nazaha.session_students x join nazaha.sessions y on y.id = x.session_id
  where x.account_id = a.id and y.id <> s.id and y.status <> 'ended' limit 1;
  if v_other is not null then
    raise exception 'NZ_IN_OTHER_SESSION' using errcode = '55000', detail = v_other;
  end if;

  select coalesce(max(ble_id), 0) + 1 into v_ble from nazaha.session_students where session_id = s.id;

  insert into nazaha.session_students(session_id, account_id, device_id, seat, ble_id, checked_in_by)
  values (s.id, a.id, p_device, nullif(trim(p_seat),''), v_ble, c.account_id)
  on conflict (session_id, account_id) do update
    set device_id = excluded.device_id,
        seat = coalesce(excluded.seat, nazaha.session_students.seat),
        checked_in_by = excluded.checked_in_by,
        relock_requested = true,
        alert = null,
        state = case when nazaha.session_students.state in ('no_device','powered_off') then 'checked_in'
                     else nazaha.session_students.state end
  returning * into ss;

  select note into v_med from nazaha.medical_exceptions
  where account_id = a.id and (valid_until is null or valid_until >= current_date);

  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, a.id, c.account_id, 'checked_in', jsonb_build_object('seat', ss.seat), 'proctor');

  return jsonb_build_object(
    'account_id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
    'faculty', a.faculty, 'seat', ss.seat, 'medical_note', v_med,
    'checked_count', (select count(*) from nazaha.session_students where session_id = s.id));
end $$;

create or replace function public.nz_checkin(p_token text, p_session_id uuid, p_qr text, p_seat text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; v_dev uuid;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;
  v_dev := nazaha.qr_device(p_qr);
  if v_dev is null then raise exception 'NZ_BAD_QR' using errcode = '22023'; end if;
  return nazaha.do_checkin(c, s, v_dev, p_seat);
end $$;

create or replace function public.nz_checkin_manual(
  p_token text, p_session_id uuid, p_number text, p_code text, p_seat text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c nazaha.ctx; s nazaha.sessions; v_dev uuid;
  v_step bigint := floor(extract(epoch from now()) / 60);
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  perform nazaha.rate_check('manual:' || p_session_id::text);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;
  select d.id into v_dev from nazaha.devices d join nazaha.accounts a on a.id = d.account_id
  where a.institution_id = s.institution_id and a.university_number = trim(p_number)
    and d.revoked_at is null order by d.created_at desc limit 1;
  if v_dev is null or trim(coalesce(p_code,'')) not in (
       nazaha.manual_code(v_dev, v_step), nazaha.manual_code(v_dev, v_step - 1), nazaha.manual_code(v_dev, v_step + 1)) then
    perform nazaha.rate_log('manual:' || p_session_id::text, false);
    raise exception 'NZ_BAD_CODE' using errcode = '22023';
  end if;
  return nazaha.do_checkin(c, s, v_dev, p_seat);
end $$;

-- No device or flat battery: recorded without a lock; the phone stays on the proctor's desk.
create or replace function public.nz_mark_no_device(
  p_token text, p_session_id uuid, p_number text, p_seat text default null, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; a nazaha.accounts; v_ble int;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  select * into a from nazaha.accounts
  where institution_id = s.institution_id and university_number = trim(p_number) and role = 'student';
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  select coalesce(max(ble_id), 0) + 1 into v_ble from nazaha.session_students where session_id = s.id;
  insert into nazaha.session_students(session_id, account_id, seat, ble_id, state, checked_in_by)
  values (s.id, a.id, nullif(trim(p_seat),''), v_ble, 'no_device', c.account_id)
  on conflict (session_id, account_id) do update set state = 'no_device', alert = null;
  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, a.id, c.account_id, 'no_device', jsonb_build_object('reason', p_reason), 'proctor');
  return jsonb_build_object('account_id', a.id, 'full_name', a.full_name, 'university_number', a.university_number);
end $$;

-- Result of the magnetometer/Bluetooth body sweep.
create or replace function public.nz_sweep(
  p_token text, p_session_id uuid, p_account_id uuid, p_result text, p_detail jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if p_result not in ('clear','detected','skipped') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  update nazaha.session_students set sweep_result = p_result, sweep_at = now(),
    alert = case when p_result = 'detected' then 'device_detected' else alert end,
    alert_at = case when p_result = 'detected' then now() else alert_at end
  where session_id = s.id and account_id = p_account_id;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, p_account_id, c.account_id, 'sweep_' || p_result, coalesce(p_detail,'{}'::jsonb), 'proctor');
end $$;

create or replace function public.nz_session_start(p_token text, p_session_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status <> 'preparing' then raise exception 'NZ_ALREADY_STARTED' using errcode = '55000'; end if;
  if not exists (select 1 from nazaha.session_students where session_id = s.id) then
    raise exception 'NZ_NO_STUDENTS' using errcode = '55000';
  end if;
  update nazaha.sessions set status = 'running', started_at = now(),
    ends_at = now() + make_interval(mins => duration_min)
  where id = s.id returning * into s;
  insert into nazaha.events(session_id, actor_id, type, detail, source)
  values (s.id, c.account_id, 'session_started', jsonb_build_object('ends_at', s.ends_at), 'proctor');
  return jsonb_build_object('started_at', s.started_at, 'ends_at', s.ends_at);
end $$;

create or replace function public.nz_session_extend(p_token text, p_session_id uuid, p_minutes int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status <> 'running' or p_minutes not between 1 and 120 then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  update nazaha.sessions set ends_at = ends_at + make_interval(mins => p_minutes),
    duration_min = duration_min + p_minutes where id = s.id returning * into s;
  insert into nazaha.events(session_id, actor_id, type, detail, source)
  values (s.id, c.account_id, 'session_extended', jsonb_build_object('minutes', p_minutes), 'proctor');
  return jsonb_build_object('ends_at', s.ends_at);
end $$;

create or replace function public.nz_session_end(p_token text, p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  update nazaha.sessions set status = 'ended', ended_at = now(),
    ends_at = least(coalesce(ends_at, now()), now()) where id = s.id and status <> 'ended';
  insert into nazaha.events(session_id, actor_id, type, source) values (s.id, c.account_id, 'session_ended', 'proctor');
end $$;

-- Live hall state for the proctor.
create or replace function public.nz_session_state(p_token text, p_session_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; v_students jsonb;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  perform nazaha.expire_sessions();
  s := nazaha.proctor_session(c, p_session_id);

  select coalesce(jsonb_agg(x.j order by x.rank, x.seat nulls last, x.name), '[]'::jsonb) into v_students
  from (
    select nazaha.status_rank(nazaha.student_status(ss, s)) as rank, ss.seat, a.full_name as name,
      jsonb_build_object(
        'account_id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
        'seat', ss.seat, 'ble_id', ss.ble_id, 'status', nazaha.student_status(ss, s),
        'alert_at', ss.alert_at, 'battery', ss.last_battery, 'sweep', ss.sweep_result,
        'violation', ss.violation, 'excused', ss.excused,
        'last_seen', greatest(ss.last_heartbeat_at, ss.last_ble_at),
        'medical_note', (select note from nazaha.medical_exceptions m
                         where m.account_id = a.id and (m.valid_until is null or m.valid_until >= current_date))
      ) as j
    from nazaha.session_students ss join nazaha.accounts a on a.id = ss.account_id
    where ss.session_id = s.id
  ) x;

  return jsonb_build_object(
    'server_now', now(),
    'session', jsonb_build_object(
      'id', s.id, 'status', s.status, 'course_name', s.course_name, 'hall_name', s.hall_name,
      'duration_min', s.duration_min, 'started_at', s.started_at, 'ends_at', s.ends_at,
      'join_code', s.join_code, 'ble_code', s.ble_code),
    'students', v_students,
    'counts', jsonb_build_object(
      'total', jsonb_array_length(v_students),
      'red', (select count(*) from jsonb_array_elements(v_students) e where nazaha.status_rank(e->>'status') = 0),
      'locked', (select count(*) from jsonb_array_elements(v_students) e where e->>'status' in ('locked','asleep','ready'))));
end $$;

-- Proctor decision on a student alert.
create or replace function public.nz_decide(
  p_token text, p_session_id uuid, p_account_id uuid, p_decision text, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; ss nazaha.session_students; v_status text;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  select * into ss from nazaha.session_students where session_id = s.id and account_id = p_account_id;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  v_status := nazaha.student_status(ss, s);

  if p_decision = 'excuse' then
    update nazaha.session_students set alert = null, excused = true,
      state = case when v_status in ('offline','battery_dead') then 'powered_off' else state end
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'reactivate' then
    update nazaha.session_students set alert = null, relock_requested = true,
      state = case when state = 'no_device' then state else 'checked_in' end
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'violation' then
    update nazaha.session_students set violation = true, alert = null
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'approve_power' then
    update nazaha.session_students set state = 'powered_off'
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'deny_power' then
    update nazaha.session_students set state = 'checked_in'
    where session_id = s.id and account_id = p_account_id and state = 'power_requested';
  elsif p_decision = 'clear_violation' then
    update nazaha.session_students set violation = false
    where session_id = s.id and account_id = p_account_id;
  else
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;

  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, p_account_id, c.account_id, 'decision_' || p_decision,
          jsonb_build_object('note', p_note, 'status_before', v_status), 'proctor');
end $$;

-- Heartbeats relayed over Bluetooth by the proctor's phone (students without internet).
-- p_items: [{"b": ble_id, "bat": 0-100, "f": flags}]; flags: bit0 locked, bit1 screen on
create or replace function public.nz_ble_seen(p_token text, p_session_id uuid, p_items jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; n int;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then return 0; end if;
  with items as (
    select (e->>'b')::int as b, nullif(e->>'bat','')::int as bat, coalesce((e->>'f')::int, 0) as f
    from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
    where (e->>'b') ~ '^\d+$'
  )
  update nazaha.session_students ss set
    last_ble_at = now(),
    last_battery = coalesce(items.bat, ss.last_battery),
    locked = case when ss.last_heartbeat_at is null or ss.last_heartbeat_at < now() - interval '30 seconds'
                  then (items.f & 1) = 1 else ss.locked end,
    screen_on = (items.f & 2) = 2,
    state = case when ss.state = 'powered_off' then 'checked_in' else ss.state end
  from items where ss.session_id = s.id and ss.ble_id = items.b;
  get diagnostics n = row_count;
  return n;
end $$;
