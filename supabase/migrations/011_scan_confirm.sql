-- =====================================================================
-- نزاهة — 011: تأكيد القفل عند المسح + إطفاء الشاشة عادي
--  1) بعد ما الدكتور يمسح الطالب، بيشوف جنب اسمه إذا جواله انقفل فعلاً (locked_now).
--  2) إطفاء الشاشة بزر الباور صار عادي على الآيفون كمان («الشاشة مطفأة» بالأخضر).
--     إعادة تشغيل الآيفون وقت الامتحان بيكشفها التطبيق أول ما ينفتح (boot_unlocked → أحمر).
-- =====================================================================

create or replace function nazaha.student_status(ss nazaha.session_students, s nazaha.sessions)
returns text language plpgsql stable set search_path = '' as $$
declare
  v_alive timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at);
  v_fresh boolean := v_alive is not null and v_alive > now() - interval '30 seconds';
begin
  if ss.violation then return 'violation'; end if;
  if ss.state = 'no_device' then return 'no_device'; end if;
  if s.status = 'ended' or ss.state = 'finished' then return 'finished'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  if ss.state = 'powered_off' then return 'powered_off'; end if;
  if s.status = 'preparing' then
    if v_fresh and not ss.locked and ss.checked_in_at < now() - interval '60 seconds' then return 'not_locked'; end if;
    return 'ready';
  end if;
  if not v_fresh then
    if ss.last_status = 'screen_off' then return 'asleep'; end if;
    if coalesce(ss.last_battery, 100) <= 3 then return 'battery_dead'; end if;
    return 'offline';
  end if;
  if not ss.locked and now() - s.started_at > interval '45 seconds' then return 'not_locked'; end if;
  if s.last_ble_scan_at > now() - interval '60 seconds' and now() - s.started_at > interval '3 minutes'
     and ss.excused is not true and coalesce(ss.last_status, '') <> 'screen_off'
     and (ss.last_ble_at is null or ss.last_ble_at < now() - interval '3 minutes') then
    return 'unseen';
  end if;
  return 'locked';
end $$;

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
        -- الجوال بلّغ آخر 30 ثانية إنه مقفول فعلاً (للتأكيد عند المسح)
        'locked_now', ss.locked and greatest(ss.last_heartbeat_at, ss.last_ble_at) > now() - interval '30 seconds',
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

revoke all on all functions in schema nazaha from public, anon, authenticated;
revoke all on function public.nz_session_state(text, uuid) from public, anon, authenticated;
grant execute on function public.nz_session_state(text, uuid) to anon, authenticated, service_role;
