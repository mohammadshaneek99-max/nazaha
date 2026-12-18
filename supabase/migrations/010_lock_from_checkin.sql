-- =====================================================================
-- نزاهة — 010: القفل من لحظة المسح + كشف الإطفاء
--  1) الجوال بينقفل من لحظة ما الدكتور يمسح الـ QR (قبل «ابدأ الامتحان»):
--     إذا الجهاز بيحكي إنه مش مقفول بعد دقيقة من المسح → «غير مقفول» بالأحمر.
--     ومحاولات الخروج والإطفاء بتنحسب من لحظة المسح كمان.
--  2) آيفون: الآيفون ما بيبلّغ التطبيق وقت الإطفاء، فإطفاء الشاشة على الآيفون بيطلع
--     برتقالي «الشاشة مطفأة — تحقّق منه» بدل الأخضر (الشاشة أصلاً بتضل شغّالة وقت الامتحان).
--  3) الجوال رجع اشتغل بنص الامتحان بدون موافقة المراقب → «أُطفئ بدون إذن» بالأحمر.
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
    -- انمسح من أكثر من دقيقة والجهاز بيحكي إنه مش مقفول
    if v_fresh and not ss.locked and ss.checked_in_at < now() - interval '60 seconds' then
      return 'not_locked';
    end if;
    return 'ready';
  end if;

  -- الامتحان جارٍ
  if not v_fresh then
    if ss.last_status = 'screen_off' then
      if ss.excused is not true
         and exists (select 1 from nazaha.devices d where d.id = ss.device_id and d.platform = 'ios') then
        return 'asleep_check';
      end if;
      return 'asleep';
    end if;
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

create or replace function nazaha.status_rank(p text) returns int language sql immutable set search_path = '' as $$
  select case
    when p in ('violation','exit_attempt','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown') then 0
    when p in ('power_requested','unseen','asleep_check') then 1
    when p in ('no_device','powered_off','battery_dead') then 2
    else 3 end
$$;

-- أحداث جهاز الطالب: تنحسب من لحظة المسح (تحضير أو جارٍ)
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
  v_live boolean;
  v_unapproved_boot boolean;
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

  if ss.session_id is null or s.status = 'ended' or ss.state in ('no_device','finished') then
    return jsonb_build_object('ok', true);
  end if;

  v_live := s.status in ('preparing','running');
  v_unapproved_boot := p_type = 'boot_locked' and coalesce(p_detail->>'approved', 'false') <> 'true'
                       and ss.state <> 'powered_off';

  update nazaha.session_students set
    alert = case
      when v_live and p_type = 'exit_attempt' then 'exit_attempt'
      when v_live and p_type = 'boot_unlocked' then 'unlocked_boot'
      when v_live and p_type = 'lock_failed' then 'not_locked'
      when v_live and p_type = 'shutdown' and state not in ('powered_off') then 'unexpected_shutdown'
      when v_live and v_unapproved_boot then 'unexpected_shutdown'
      else alert end,
    alert_at = case when v_live and (p_type in ('exit_attempt','boot_unlocked','lock_failed','shutdown') or v_unapproved_boot)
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

revoke all on all functions in schema nazaha from public, anon, authenticated;
revoke all on function public.nz_student_event(text, text, jsonb, int, timestamptz) from public, anon, authenticated;
grant execute on function public.nz_student_event(text, text, jsonb, int, timestamptz) to anon, authenticated, service_role;
