-- 013: حدود على المدخلات عشان ما حدا يعبّي القاعدة.
--  * تفاصيل الأحداث محصورة بـ 2KB وكائن JSON بس.
--  * 60 حدث بالدقيقة لكل طالب كحد أعلى (بتوقيت السيرفر مش الجهاز).
--  * نبضات البلوتوث: 500 عنصر بالطلب كحد أعلى، والأرقام بتتحقق قبل ما تنقرى.

alter table nazaha.events add column if not exists created_at timestamptz not null default now();
update nazaha.events set created_at = at where created_at <> at; -- الأحداث القديمة تاخذ وقتها الأصلي
create index if not exists events_account_created_idx on nazaha.events (account_id, created_at desc);

create or replace function nazaha.clip_detail(j jsonb) returns jsonb
language sql immutable set search_path to '' as $$
  select case
    when j is null then '{}'::jsonb
    when jsonb_typeof(j) <> 'object' then jsonb_build_object('invalid', jsonb_typeof(j))
    when octet_length(j::text) > 2048 then jsonb_build_object('truncated', true)
    else j end
$$;
revoke all on function nazaha.clip_detail(jsonb) from public, anon, authenticated;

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
                    'boot_unlocked','screen_off','screen_on','lock_started','lock_failed','lock_ended','permission_missing') then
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
      when v_live and p_type = 'exit_attempt' then 'exit_attempt'
      when v_live and p_type = 'boot_unlocked' then 'unlocked_boot'
      when v_live and p_type = 'lock_failed' then 'not_locked'
      when v_live and p_type = 'shutdown' and state not in ('powered_off') then 'unexpected_shutdown'
      when v_live and v_unapproved_boot then 'unexpected_shutdown'
      else alert end,
    alert_at = case when v_live and (p_type in ('exit_attempt','boot_unlocked','lock_failed','shutdown') or v_unapproved_boot) then v_at else alert_at end,
    state = case
      when p_type = 'power_request' and state = 'checked_in' then 'power_requested'
      when p_type = 'power_cancel' and state = 'power_requested' then 'checked_in'
      else state end,
    last_status = case when p_type in ('screen_off','screen_on','shutdown') then p_type else last_status end,
    last_battery = coalesce(case when p_battery between 0 and 100 then p_battery end, last_battery)
  where session_id = ss.session_id and account_id = c.account_id;
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION public.nz_sweep(p_token text, p_session_id uuid, p_account_id uuid, p_result text, p_detail jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  values (s.id, p_account_id, c.account_id, 'sweep_' || p_result, nazaha.clip_detail(p_detail), 'proctor');
end $function$;

CREATE OR REPLACE FUNCTION public.nz_ble_seen(p_token text, p_session_id uuid, p_items jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c nazaha.ctx; s nazaha.sessions; n int;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then return 0; end if;
  if jsonb_typeof(coalesce(p_items, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_items, '[]'::jsonb)) > 500 then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  update nazaha.sessions set last_ble_scan_at = now() where id = s.id;
  with items as (
    select (e->>'b')::int as b, case when (e->>'bat') ~ '^\d{1,3}$' then least((e->>'bat')::int, 100) end as bat, case when (e->>'f') ~ '^\d{1,3}$' then (e->>'f')::int else 0 end as f
    from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e where (e->>'b') ~ '^\d{1,9}$'
  )
  update nazaha.session_students ss set
    last_ble_at = now(), last_battery = coalesce(items.bat, ss.last_battery),
    locked = case when ss.last_heartbeat_at is null or ss.last_heartbeat_at < now() - interval '30 seconds' then (items.f & 1) = 1 else ss.locked end,
    screen_on = (items.f & 2) = 2,
    state = case when ss.state = 'powered_off' then 'checked_in' else ss.state end
  from items where ss.session_id = s.id and ss.ble_id = items.b;
  get diagnostics n = row_count;
  return n;
end $function$;
