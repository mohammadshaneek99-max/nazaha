-- =====================================================================
-- نزاهة — 009: كشف تزوير الحالة بالبلوتوث
-- إذا جهاز الطالب بيحكي للسيرفر «مقفول والشاشة شغّالة»، بس جوال المراقب
-- (اللي عم يمسح البلوتوث بالقاعة) ما شاف إشارته من 3 دقائق، بيطلع للمراقب
-- تنبيه برتقالي «لم يُرصد بالبلوتوث» حتى يتأكد بعينه.
-- السبب: حدا ممكن يسرق رمز الدخول ويبعت «مقفول» من كمبيوتر، والجوال الحقيقي حر.
-- =====================================================================

alter table nazaha.sessions add column if not exists last_ble_scan_at timestamptz;

-- جوال المراقب بلّغ عن إشارات: نسجّل إنه المسح شغّال بهالقاعة
create or replace function public.nz_ble_seen(p_token text, p_session_id uuid, p_items jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; n int;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then return 0; end if;
  update nazaha.sessions set last_ble_scan_at = now() where id = s.id;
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

create or replace function nazaha.student_status(ss nazaha.session_students, s nazaha.sessions)
returns text
language plpgsql stable set search_path = '' as $$
declare
  v_alive timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at);
begin
  if ss.violation then return 'violation'; end if;
  if ss.state = 'no_device' then return 'no_device'; end if;
  if s.status = 'ended' or ss.state = 'finished' then return 'finished'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  if ss.state = 'powered_off' then return 'powered_off'; end if;
  if s.status = 'preparing' then return 'ready'; end if;
  -- الامتحان جارٍ
  if v_alive is null or v_alive < now() - interval '30 seconds' then
    if ss.last_status = 'screen_off' then return 'asleep'; end if;
    if coalesce(ss.last_battery, 100) <= 3 then return 'battery_dead'; end if;
    return 'offline';
  end if;
  if not ss.locked and now() - s.started_at > interval '45 seconds' then
    return 'not_locked';
  end if;
  -- مقفول حسب الجهاز، الشاشة شغّالة، المراقب عم يمسح البلوتوث، بس إشارة الطالب مش واصلة
  if s.last_ble_scan_at > now() - interval '60 seconds'
     and now() - s.started_at > interval '3 minutes'
     and ss.excused is not true
     and coalesce(ss.last_status, '') <> 'screen_off'
     and (ss.last_ble_at is null or ss.last_ble_at < now() - interval '3 minutes') then
    return 'unseen';
  end if;
  return 'locked';
end $$;

create or replace function nazaha.status_rank(p text) returns int
language sql immutable set search_path = '' as $$
  select case
    when p in ('violation','exit_attempt','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown') then 0
    when p in ('power_requested','unseen') then 1
    when p in ('no_device','powered_off','battery_dead') then 2
    else 3 end
$$;

revoke all on all functions in schema nazaha from public, anon, authenticated;
revoke all on function public.nz_ble_seen(text, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.nz_ble_seen(text, uuid, jsonb) to anon, authenticated, service_role;
