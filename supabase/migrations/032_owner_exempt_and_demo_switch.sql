-- 032: platform-owner exemption, and the owner-controlled demo switch.
--
-- The exemption is deliberately visible: proctors see the `exempt` status and an
-- owner_exempt event is written to the session record. The phone is not locked.

create or replace function nazaha.is_platform_owner(p_account uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select exists (
    select 1 from nazaha.accounts a
    join nazaha.platform_owners o on lower(o.email) = lower(a.email)
    where a.id = p_account and a.role = 'student' and not a.is_demo)
$$;
revoke all on function nazaha.is_platform_owner(uuid) from public, anon, authenticated;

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
  if nazaha.is_platform_owner(ss.account_id) then return 'exempt'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  if ss.state = 'powered_off' then return 'powered_off'; end if;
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

-- Record the exemption as soon as the owner is checked in.
create or replace function nazaha.log_owner_exempt()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if nazaha.is_platform_owner(new.account_id) then
    insert into nazaha.events(session_id, actor_id, type, source)
    values (new.session_id, new.account_id, 'owner_exempt', 'system');
  end if;
  return new;
end $$;

drop trigger if exists owner_exempt_logged on nazaha.session_students;
create trigger owner_exempt_logged after insert on nazaha.session_students
  for each row execute function nazaha.log_owner_exempt();

-- Demo entry on the login screen (App Review, live demos), controlled by the owner.
insert into nazaha.app_config(key, value) values ('demo_button', jsonb_build_object('enabled', false))
on conflict (key) do nothing;

create or replace function public.nz_app_config()
returns jsonb language sql stable security definer set search_path to '' as $$
  select jsonb_build_object(
    'microsoft', coalesce((select value from nazaha.app_config where key = 'microsoft'), jsonb_build_object('enabled', false)),
    'demo_button', coalesce((select (value->>'enabled')::boolean from nazaha.app_config where key = 'demo_button'), false))
$$;

create or replace function public.nz_owner_set_demo_button(p_token text, p_enabled boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  perform nazaha.owner_auth(p_token);
  update nazaha.app_config set value = jsonb_build_object('enabled', coalesce(p_enabled, false)), updated_at = now()
  where key = 'demo_button';
  return jsonb_build_object('demo_button', coalesce(p_enabled, false));
end $$;

-- Lets the owner open the demo without exposing the button to anyone else.
create or replace function public.nz_owner_demo_login(p_token text, p_role text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  perform nazaha.owner_auth(p_token);
  return public.nz_demo_login(p_role, p_device);
end $$;

grant execute on function public.nz_owner_set_demo_button(text, boolean) to anon, authenticated;
grant execute on function public.nz_owner_demo_login(text, text, jsonb) to anon, authenticated;

-- Self-check: raises CHECK_OK on success, so every row it writes is rolled back.
do $$
declare v_inst uuid; v_acc uuid; v_sess uuid; v_st text; v_tp text; r jsonb;
begin
  begin
    select id into v_inst from nazaha.institutions where code = 'hu';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
    values (v_inst, 'student', '00032001', 'فحص', 'zz-owner-check@std.hu.edu.jo') returning id into v_acc;
    insert into nazaha.platform_owners(email, full_name) values ('zz-owner-check@std.hu.edu.jo', 'فحص');
    v_tp := public.nz_demo_login('proctor', '{}')->>'token';
    r := public.nz_session_open(v_tp, null, 'فحص 32', 'قاعة 32', 60);
    v_sess := coalesce((r->>'id')::uuid, (r->'session'->>'id')::uuid);
    insert into nazaha.session_students(session_id, account_id, seat, ble_id, state, checked_in_at, alert)
    values (v_sess, v_acc, 'A1', 32001, 'checked_in', now(), 'exit_attempt');
    perform public.nz_session_start(v_tp, v_sess);
    select nazaha.student_status(x, s) into v_st from nazaha.session_students x, nazaha.sessions s
    where x.session_id = v_sess and s.id = v_sess;
    if v_st <> 'exempt' then raise exception 'owner not exempt: %', v_st; end if;
    if not exists (select 1 from nazaha.events where session_id = v_sess and type = 'owner_exempt') then
      raise exception 'owner_exempt event missing';
    end if;
    r := public.nz_app_config();
    if r->'demo_button' is null then raise exception 'demo_button missing'; end if;
    begin
      perform public.nz_owner_demo_login('bad-token', 'proctor', '{}'::jsonb);
      raise exception 'demo login without owner token';
    exception when others then
      if sqlerrm = 'demo login without owner token' then raise; end if;
    end;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $$;
