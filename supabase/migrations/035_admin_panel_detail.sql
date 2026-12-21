-- 035: richer data for the institution panel.
--  1. nz_admin_student_profile: one student's full file (devices, exam history,
--     events, appeals, medical). Admins see the medical text; deans see only that
--     one exists, and only for students of their faculty.
--  2. nz_admin_overview: per-session red/amber/grey/green split and timing, today's
--     KPIs, a live feed of the latest alerts and decisions, and a 7-day trend.
--  3. nz_session_state / dean session detail: check-in time and device per student.

create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path to '' as $$
declare d text;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_from in d) = 0 then raise exception 'PATCH_MISS % : %', p_fn, p_from; end if;
  execute replace(d, p_from, p_to);
end $$;

-- ---------- 3. Per-student device and check-in time ----------
select nazaha._patch('public.nz_session_state(text,uuid)'::regprocedure,
  $a$'seat', ss.seat, 'ble_id', ss.ble_id,$a$,
  $b$'seat', ss.seat, 'ble_id', ss.ble_id, 'checked_in_at', ss.checked_in_at,
        'device', (select jsonb_build_object('platform', d.platform, 'model', d.model, 'app_version', d.app_version)
                   from nazaha.devices d where d.id = ss.device_id),$b$);

select nazaha._patch('public.nz_admin_session_detail(text,uuid)'::regprocedure,
  $a$'seat', x.seat, 'status', nazaha.student_status(x, s), 'battery', x.last_battery,$a$,
  $b$'seat', x.seat, 'status', nazaha.student_status(x, s), 'battery', x.last_battery,
          'checked_in_at', x.checked_in_at, 'alert_at', x.alert_at, 'sweep', x.sweep_result,
          'last_seen', greatest(x.last_heartbeat_at, x.last_ble_at),
          'device', (select jsonb_build_object('platform', d.platform, 'model', d.model, 'app_version', d.app_version)
                     from nazaha.devices d where d.id = x.device_id),$b$);

drop function nazaha._patch(regprocedure, text, text);

-- Alert-type events, shared by the overview feed and the profile counters.
create or replace function nazaha.is_alert_event(p_type text)
returns boolean language sql immutable set search_path to '' as $$
  select p_type in ('exit_attempt','screen_opened','boot_unlocked','lock_failed','shutdown','sweep_detected','power_request')
$$;

-- ---------- 2. Overview ----------
create or replace function public.nz_admin_overview(p_token text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_today date := (now() at time zone 'Asia/Amman')::date;
begin
  c := nazaha.auth(p_token, array['admin']);
  perform nazaha.expire_sessions();
  return jsonb_build_object(
    'server_now', now(),
    'security_test', nazaha.security_test_on(c.institution_id),
    'running', coalesce((
      select jsonb_agg(j order by (j->>'red')::int desc, j->>'created_at' desc) from (
        select jsonb_build_object(
          'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
          'created_at', s.created_at, 'started_at', s.started_at, 'ends_at', s.ends_at, 'duration_min', s.duration_min,
          'proctor', (select full_name from nazaha.accounts where id = s.opened_by),
          'proctors', 1 + (select count(*) from nazaha.session_proctors sp where sp.session_id = s.id and sp.account_id <> s.opened_by),
          'students', count(ss.account_id),
          'red',   count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 0),
          'amber', count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 1),
          'grey',  count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 2),
          'ok',    count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 3),
          'last_alert_at', max(ss.alert_at)) j
        from nazaha.sessions s
        left join nazaha.session_students ss on ss.session_id = s.id
        where s.institution_id = c.institution_id and s.status <> 'ended'
        group by s.id) q), '[]'::jsonb),
    'today', (
      select jsonb_build_object(
        'sessions', count(distinct s.id),
        'students', count(distinct ss.account_id),
        'proctors', count(distinct s.opened_by),
        'violations', count(*) filter (where ss.violation),
        'excused', count(*) filter (where ss.excused))
      from nazaha.sessions s left join nazaha.session_students ss on ss.session_id = s.id
      where s.institution_id = c.institution_id and (s.created_at at time zone 'Asia/Amman')::date = v_today)
      || jsonb_build_object('alerts', (
        select count(*) from nazaha.events e join nazaha.sessions s on s.id = e.session_id
        where s.institution_id = c.institution_id and nazaha.is_alert_event(e.type)
          and (e.at at time zone 'Asia/Amman')::date = v_today)),
    'recent', coalesce((
      select jsonb_agg(j order by j->>'at' desc) from (
        select jsonb_build_object('at', e.at, 'type', e.type, 'session_id', s.id,
          'course_name', s.course_name, 'hall_name', s.hall_name,
          'student', st.full_name, 'student_id', st.id, 'student_number', st.university_number,
          'actor', ac.full_name) j
        from nazaha.events e join nazaha.sessions s on s.id = e.session_id
        left join nazaha.accounts st on st.id = e.account_id and st.role = 'student'
        left join nazaha.accounts ac on ac.id = e.actor_id and ac.role <> 'student'
        where s.institution_id = c.institution_id and e.at > now() - interval '24 hours'
          and (nazaha.is_alert_event(e.type) or e.type like 'decision_%')
        order by e.at desc limit 15) q), '[]'::jsonb),
    'week', coalesce((
      select jsonb_agg(jsonb_build_object('day', d.day, 'sessions', d.sessions, 'students', d.students, 'violations', d.violations) order by d.day)
      from (
        select g.day::date as day,
          (select count(*) from nazaha.sessions s where s.institution_id = c.institution_id
             and (s.created_at at time zone 'Asia/Amman')::date = g.day::date) as sessions,
          (select count(distinct ss.account_id) from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
             where s.institution_id = c.institution_id and (s.created_at at time zone 'Asia/Amman')::date = g.day::date) as students,
          (select count(*) from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
             where s.institution_id = c.institution_id and ss.violation and (s.created_at at time zone 'Asia/Amman')::date = g.day::date) as violations
        from generate_series(v_today - 6, v_today, interval '1 day') g(day)) d), '[]'::jsonb));
end $$;

-- ---------- 1. Student profile ----------
create or replace function public.nz_admin_student_profile(p_token text, p_account_id uuid)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_fac text; a nazaha.accounts; v_admin boolean;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  v_admin := v_fac is null;
  select * into a from nazaha.accounts
  where id = p_account_id and institution_id = c.institution_id and role = 'student' and deleted_at is null;
  if not found or (v_fac is not null and a.faculty is distinct from v_fac) then
    raise exception 'NZ_NOT_FOUND' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'account', jsonb_build_object('id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
      'faculty', a.faculty, 'email', a.email, 'active', a.active, 'activated', a.password_hash is not null,
      'created_at', a.created_at),
    'medical', (select jsonb_build_object('note', case when v_admin then m.note end, 'valid_until', m.valid_until,
                  'current', m.valid_until is null or m.valid_until >= current_date)
                from nazaha.medical_exceptions m where m.account_id = a.id),
    'devices', coalesce((select jsonb_agg(jsonb_build_object('platform', d.platform, 'model', d.model,
                  'app_version', d.app_version, 'created_at', d.created_at, 'last_seen_at', d.last_seen_at,
                  'revoked_at', d.revoked_at, 'revoked_reason', d.revoked_reason) order by d.created_at desc)
                from nazaha.devices d where d.account_id = a.id), '[]'::jsonb),
    'exams', coalesce((select jsonb_agg(j order by j->>'created_at' desc) from (
                select jsonb_build_object('session_id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name,
                  'created_at', s.created_at, 'started_at', s.started_at, 'session_status', s.status,
                  'seat', ss.seat, 'checked_in_at', ss.checked_in_at, 'status', nazaha.student_status(ss, s),
                  'violation', ss.violation, 'excused', ss.excused,
                  'alerts', (select count(*) from nazaha.events e where e.session_id = s.id and e.account_id = a.id
                               and nazaha.is_alert_event(e.type))) j
                from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
                where ss.account_id = a.id) q), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(j order by j->>'at' desc) from (
                select jsonb_build_object('at', e.at, 'type', e.type, 'session_id', s.id,
                  'course_name', s.course_name, 'actor', ac.full_name) j
                from nazaha.events e join nazaha.sessions s on s.id = e.session_id
                left join nazaha.accounts ac on ac.id = e.actor_id and ac.id <> a.id
                where e.account_id = a.id
                order by e.at desc limit 100) q), '[]'::jsonb),
    'appeals', coalesce((select jsonb_agg(jsonb_build_object('id', ap.id, 'session_id', ap.session_id,
                  'course_name', s.course_name, 'text', ap.text, 'status', ap.status,
                  'decision_note', ap.decision_note, 'created_at', ap.created_at, 'decided_at', ap.decided_at) order by ap.created_at desc)
                from nazaha.appeals ap join nazaha.sessions s on s.id = ap.session_id
                where ap.account_id = a.id), '[]'::jsonb));
end $$;
revoke all on function public.nz_admin_student_profile(text, uuid) from public;
grant execute on function public.nz_admin_student_profile(text, uuid) to anon, authenticated;

-- Self-check: raises CHECK_OK on success, so every row it writes is rolled back.
do $$
declare inst uuid; tp text; ta text; o jsonb; sid uuid; st uuid; r jsonb; row_ jsonb;
begin
  begin
    select id into inst from nazaha.institutions where code = 'demo';
    tp := public.nz_demo_login('proctor', '{}')->>'token';
    ta := public.nz_demo_admin_login('{}')->>'token';
    o := public.nz_session_open(tp, null, 'فحص 35', 'قاعة 35', 60);
    sid := coalesce((o->>'id')::uuid, (o->'session'->>'id')::uuid);
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty)
    values (inst, 'student', '8035001', 'طالب 35', 'كلية 35') returning id into st;
    insert into nazaha.session_students(session_id, account_id, seat, ble_id, state, checked_in_at, alert, alert_at)
    values (sid, st, 'C3', 35001, 'checked_in', now(), 'exit_attempt', now());
    insert into nazaha.events(session_id, account_id, type, source) values (sid, st, 'exit_attempt', 'device');
    perform public.nz_session_start(tp, sid);

    r := public.nz_admin_overview(ta);
    if r->'today'->'alerts' is null or r->'week' is null or jsonb_array_length(r->'week') <> 7 then
      raise exception 'overview shape: %', left(r::text, 200);
    end if;
    select x into row_ from jsonb_array_elements(r->'running') x where x->>'id' = sid::text;
    if row_ is null or (row_->>'red')::int <> 1 or (row_->>'students')::int <> 1 then
      raise exception 'overview counts: %', row_;
    end if;
    if not exists (select 1 from jsonb_array_elements(r->'recent') x where x->>'student_id' = st::text) then
      raise exception 'recent feed missing the alert';
    end if;

    r := public.nz_admin_student_profile(ta, st);
    if r->'account'->>'university_number' <> '8035001' or jsonb_array_length(r->'exams') <> 1
       or ((r->'exams'->0)->>'alerts')::int <> 1 then
      raise exception 'profile: %', left(r::text, 300);
    end if;

    r := public.nz_session_state(tp, sid);
    if not ((r->'students'->0) ? 'checked_in_at') then raise exception 'session_state missing checked_in_at'; end if;

    begin
      perform public.nz_admin_student_profile(ta, gen_random_uuid());
      raise exception 'profile of unknown account';
    exception when others then
      if sqlerrm = 'profile of unknown account' then raise; end if;
    end;
    begin
      perform public.nz_admin_student_profile(tp, st);
      raise exception 'proctor read profile';
    exception when others then
      if sqlerrm = 'proctor read profile' then raise; end if;
    end;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $$;
