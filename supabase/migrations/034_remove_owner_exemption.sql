-- 034: remove the platform-owner exemption from exam enforcement.
--
-- The owner's student account is now treated like any other: it locks, it is
-- monitored, and it never shows a special status. The platform_owners table and
-- the owner console stay unchanged — ownership still grants the dashboard, just
-- no exemption inside an exam. Reverses the student_status change and the
-- owner_exempt trigger from migration 032; keeps the 033 security-test branch.

drop trigger if exists owner_exempt_logged on nazaha.session_students;
drop function if exists nazaha.log_owner_exempt();

create or replace function nazaha.student_status(ss nazaha.session_students, s nazaha.sessions)
returns text language plpgsql stable set search_path to '' as $$
declare
  v_alive timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at);
  v_fresh boolean := v_alive is not null and v_alive > now() - interval '30 seconds';
  v_screen_off boolean := ss.last_status = 'screen_off' or ss.screen_on is false;
begin
  if ss.violation then return 'violation'; end if;
  if ss.state = 'no_device' then return 'no_device'; end if;
  if s.status = 'ended' or ss.state = 'finished' then return 'finished'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  if ss.state = 'powered_off' then return 'powered_off'; end if;
  if nazaha.security_test_on(s.institution_id)
     and (ss.last_heartbeat_at is null or ss.last_heartbeat_at < now() - interval '30 seconds') then
    return case when s.status = 'preparing' then 'ready' else 'asleep' end;
  end if;
  if s.status = 'preparing' then
    if v_fresh and not ss.locked and not v_screen_off and ss.checked_in_at < now() - interval '60 seconds' then return 'not_locked'; end if;
    return 'ready';
  end if;
  if v_screen_off then
    if ss.excused is true or (v_alive is not null and v_alive > now() - interval '5 minutes') then return 'asleep'; end if;
    return 'asleep_check';
  end if;
  if not v_fresh then
    if coalesce(ss.last_battery, 100) <= 3 then return 'battery_dead'; end if;
    return 'offline';
  end if;
  if not ss.locked and now() - s.started_at > interval '45 seconds' then return 'not_locked'; end if;
  if s.last_ble_scan_at > now() - interval '60 seconds' and now() - s.started_at > interval '3 minutes'
     and ss.excused is not true
     and (ss.last_ble_at is null or ss.last_ble_at < now() - interval '3 minutes') then
    return 'unseen';
  end if;
  return 'locked';
end $$;

-- is_platform_owner is no longer used by enforcement; keep it, it is harmless and
-- callable only by privileged roles.

-- Self-check: the owner account now enforces like any student.
do $$
declare v_inst uuid; v_acc uuid; v_sess uuid; v_st text; v_tp text; r jsonb;
begin
  begin
    select id into v_inst from nazaha.institutions where code = 'hu';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
    values (v_inst, 'student', '00034001', 'فحص', 'zz-owner-check34@std.hu.edu.jo') returning id into v_acc;
    insert into nazaha.platform_owners(email, full_name) values ('zz-owner-check34@std.hu.edu.jo', 'فحص');
    -- a platform owner is no longer exempt inside an exam
    if not nazaha.is_platform_owner(v_acc) then raise exception 'owner check broken'; end if;
    v_tp := public.nz_demo_login('proctor', '{}')->>'token';
    r := public.nz_session_open(v_tp, null, 'فحص 34', 'قاعة 34', 60);
    v_sess := coalesce((r->>'id')::uuid, (r->'session'->>'id')::uuid);
    insert into nazaha.session_students(session_id, account_id, seat, ble_id, state, checked_in_at, alert)
    values (v_sess, v_acc, 'A1', 34001, 'checked_in', now(), 'exit_attempt');
    perform public.nz_session_start(v_tp, v_sess);
    select nazaha.student_status(x, s) into v_st from nazaha.session_students x, nazaha.sessions s
    where x.session_id = v_sess and s.id = v_sess;
    -- must NOT be exempt; the pending alert must surface
    if v_st = 'exempt' then raise exception 'still exempt'; end if;
    if v_st <> 'exit_attempt' then raise exception 'expected exit_attempt, got %', v_st; end if;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $$;
