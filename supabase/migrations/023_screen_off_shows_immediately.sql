-- 023: أول ما الطالب يطفي الشاشة بيبين عند المراقب «الشاشة مطفأة» دغري (كان يتأخر لحد 30 ثانية ويبين «الشاشة شغّالة»).
CREATE OR REPLACE FUNCTION nazaha.student_status(ss nazaha.session_students, s nazaha.sessions)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_alive timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at);
  v_fresh boolean := v_alive is not null and v_alive > now() - interval '30 seconds';
  -- الشاشة مطفأة: آخر خبر من الجوال «انطفت الشاشة»، أو نبضة بتقول إنها مطفأة
  v_screen_off boolean := ss.last_status = 'screen_off' or ss.screen_on is false;
begin
  if ss.violation then return 'violation'; end if;
  if ss.state = 'no_device' then return 'no_device'; end if;
  if s.status = 'ended' or ss.state = 'finished' then return 'finished'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  if ss.state = 'powered_off' then return 'powered_off'; end if;
  if s.status = 'preparing' then
    if v_fresh and not ss.locked and not v_screen_off and ss.checked_in_at < now() - interval '60 seconds' then return 'not_locked'; end if;
    return 'ready';
  end if;
  -- أول ما الطالب يطفي الشاشة بيبين «الشاشة مطفأة» دغري، بدون انتظار 30 ثانية
  if v_screen_off then return 'asleep'; end if;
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
end $function$
;
