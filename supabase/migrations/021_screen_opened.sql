-- 021: قاعدة «اطفي الشاشة وما تفتح الجوال»: فتح قفل الجوال وقت الامتحان بيتسجّل حالة حمراء «فتح جواله».
CREATE OR REPLACE FUNCTION nazaha.status_rank(p text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p in ('violation','exit_attempt','screen_opened','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown') then 0
    when p in ('power_requested','unseen','asleep_check') then 1
    when p in ('no_device','powered_off','battery_dead') then 2
    else 3 end
$function$;

CREATE OR REPLACE FUNCTION public.nz_student_event(p_token text, p_type text, p_detail jsonb DEFAULT '{}'::jsonb, p_battery integer DEFAULT NULL::integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c nazaha.ctx; ss nazaha.session_students; s nazaha.sessions;
  v_at timestamptz := case when p_at between now() - interval '6 hours' and now() + interval '1 minute' then p_at else now() end;
  v_live boolean; v_unapproved_boot boolean;
begin
  c := nazaha.auth(p_token, array['student']);
  if p_type not in ('exit_attempt','power_request','power_cancel','shutdown','boot_locked',
                    'boot_unlocked','screen_off','screen_on','lock_started','lock_failed','lock_ended','permission_missing','screen_opened') then
    raise exception 'NZ_BAD_EVENT' using errcode = '22023';
  end if;
  select x.* into ss from nazaha.session_students x join nazaha.sessions y on y.id = x.session_id
  where x.account_id = c.account_id and y.created_at > now() - interval '14 hours'
    and (y.status <> 'ended' or y.ended_at > v_at)
  order by y.created_at desc limit 1;
  if found then select * into s from nazaha.sessions where id = ss.session_id; end if;
  -- حد أعلى: 60 حدث بالدقيقة لكل حساب (بتوقيت السيرفر). الجهاز الطبيعي بيبعث أقل بكثير.
  if (select count(*) from nazaha.events x where x.account_id = c.account_id and x.created_at > now() - interval '1 minute') < 60 then
    insert into nazaha.events(session_id, account_id, actor_id, type, detail, battery, source, at)
    values (ss.session_id, c.account_id, c.account_id, p_type, nazaha.clip_detail(p_detail), case when p_battery between 0 and 100 then p_battery end, 'device', v_at);
  end if;
  if ss.session_id is null or s.status = 'ended' or ss.state in ('no_device','finished') then
    return jsonb_build_object('ok', true);
  end if;
  v_live := s.status in ('preparing','running');
  v_unapproved_boot := p_type = 'boot_locked' and coalesce(p_detail->>'approved', 'false') <> 'true' and ss.state <> 'powered_off';
  update nazaha.session_students set
    alert = case
      when v_live and p_type = 'screen_opened' then 'screen_opened'
      when v_live and p_type = 'exit_attempt' and alert is distinct from 'screen_opened' then 'exit_attempt'
      when v_live and p_type = 'exit_attempt' then alert
      when v_live and p_type = 'boot_unlocked' then 'unlocked_boot'
      when v_live and p_type = 'lock_failed' then 'not_locked'
      when v_live and p_type = 'shutdown' and state not in ('powered_off') then 'unexpected_shutdown'
      when v_live and v_unapproved_boot then 'unexpected_shutdown'
      else alert end,
    alert_at = case when v_live and (p_type in ('exit_attempt','screen_opened','boot_unlocked','lock_failed','shutdown') or v_unapproved_boot) then v_at else alert_at end,
    state = case
      when p_type = 'power_request' and state = 'checked_in' then 'power_requested'
      when p_type = 'power_cancel' and state = 'power_requested' then 'checked_in'
      else state end,
    last_status = case when p_type in ('screen_off','screen_on','shutdown') then p_type else last_status end,
    last_battery = coalesce(case when p_battery between 0 and 100 then p_battery end, last_battery)
  where session_id = ss.session_id and account_id = c.account_id;
  return jsonb_build_object('ok', true);
end $function$;

alter table nazaha.session_students
  drop constraint session_students_alert_check,
  add constraint session_students_alert_check check (alert = any (array['exit_attempt','screen_opened','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown']));
