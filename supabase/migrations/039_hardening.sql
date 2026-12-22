-- Fixes from the four-angle review of 2026-12-22 (cheating student, attacker, web panel, exam hall).
-- Apply after 038. App build 27 keeps working: every existing signature is unchanged.
--
-- Rollback: restore the replaced functions from 001-038, then drop the columns, table column and
-- constraints added here. No existing data is removed except expired sign-in attempts.

create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path = '' as $$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_from in d) = 0 then raise exception 'patch did not apply to % : %', p_fn, left(p_from, 80); end if;
  execute replace(d, p_from, p_to);
end $$;

-- ================================================================ data

alter table nazaha.session_students
  add column warning text check (warning in
    ('screen_lit', 'phone_moved', 'camera_opened', 'call_connected', 'monitor_gap', 'app_covered')),
  add column warning_at timestamptz,
  add column power_approved_at timestamptz,
  add column excused_at timestamptz;
update nazaha.session_students set excused_at = now() where excused;

-- The phone numbers its events, so a retry after a lost reply is stored once.
alter table nazaha.events add column client_id uuid;
create unique index events_client_id_uq on nazaha.events (account_id, client_id) where client_id is not null;

-- Billing writes its audit rows as 'owner'; the original check refused them, so every invoice failed.
alter table nazaha.events drop constraint events_source_check;
alter table nazaha.events add constraint events_source_check
  check (source in ('device', 'ble', 'proctor', 'admin', 'system', 'owner'));

alter table nazaha.login_attempts add column ip text;

-- ================================================================ status

-- Amber: the proctor should look, nobody is accused.
create or replace function nazaha.status_rank(p text)
returns int language sql immutable set search_path = '' as $$
  select case
    when p in ('violation','exit_attempt','screen_opened','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown') then 0
    when p in ('power_requested','unseen','asleep_check','screen_lit','phone_moved','camera_opened','call_connected','monitor_gap','app_covered') then 1
    when p in ('no_device','powered_off','battery_dead') then 2
    else 3 end
$$;

create or replace function nazaha.student_status(ss nazaha.session_students, s nazaha.sessions)
returns text language plpgsql stable set search_path = '' as $$
declare
  v_alive timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at);
  v_fresh boolean := v_alive is not null and v_alive > now() - interval '30 seconds';
  v_screen_off boolean := ss.last_status = 'screen_off' or ss.screen_on is false;
  v_excused boolean := ss.excused and ss.excused_at > now() - interval '10 minutes';
begin
  if ss.violation then return 'violation'; end if;
  if ss.state = 'no_device' then return 'no_device'; end if;
  if s.status = 'ended' or ss.state = 'finished' then return 'finished'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  -- Approved to switch off. A phone still reporting two minutes later is judged like any other.
  if ss.state = 'powered_off'
     and not (v_fresh and coalesce(ss.power_approved_at, now()) < now() - interval '2 minutes') then
    return 'powered_off';
  end if;
  if ss.warning is not null and ss.warning_at > now() - interval '3 minutes' and s.status = 'running' then
    return ss.warning;
  end if;
  if nazaha.security_test_on(s.institution_id)
     and (ss.last_heartbeat_at is null or ss.last_heartbeat_at < now() - interval '30 seconds') then
    return case when s.status = 'preparing' then 'ready' else 'asleep' end;
  end if;
  if s.status = 'preparing' then
    if v_fresh and not ss.locked and not v_screen_off and ss.checked_in_at < now() - interval '60 seconds' then return 'not_locked'; end if;
    return 'ready';
  end if;
  if v_screen_off then
    if v_excused or (v_alive is not null and v_alive > now() - interval '3 minutes') then return 'asleep'; end if;
    return 'asleep_check';
  end if;
  if not v_fresh then
    -- A late student's phone needs a moment to enter exam mode.
    if ss.checked_in_at > now() - interval '60 seconds' then return 'ready'; end if;
    if coalesce(ss.last_battery, 100) <= 3 then return 'battery_dead'; end if;
    return 'offline';
  end if;
  if not ss.locked and now() - greatest(s.started_at, ss.checked_in_at) > interval '45 seconds' then return 'not_locked'; end if;
  if s.last_ble_scan_at > now() - interval '60 seconds' and now() - greatest(s.started_at, ss.checked_in_at) > interval '3 minutes'
     and not v_excused
     and (ss.last_ble_at is null or ss.last_ble_at < now() - interval '3 minutes') then
    return 'unseen';
  end if;
  return 'locked';
end $$;

-- ================================================================ student phone

create or replace function public.nz_student_state(
  p_token text, p_battery int default null, p_status text default null, p_locked boolean default false, p_screen_on boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; ss nazaha.session_students; s nazaha.sessions; v_relock boolean := false;
begin
  c := nazaha.auth(p_token, array['student']);
  perform nazaha.expire_sessions();
  select x.* into ss from nazaha.session_students x
  join nazaha.sessions y on y.id = x.session_id
  where x.account_id = c.account_id
    and (y.status in ('preparing','running') or y.ended_at > now() - interval '2 minutes')
    and y.created_at > now() - interval '14 hours'
  order by (x.state not in ('no_device','finished')) desc, y.created_at desc limit 1;
  if not found then
    return jsonb_build_object('server_now', now(), 'session', null);
  end if;
  select * into s from nazaha.sessions where id = ss.session_id;
  if s.status <> 'ended' and ss.state <> 'no_device' then
    update nazaha.session_students set
      last_heartbeat_at = now(),
      last_battery = coalesce(case when p_battery between 0 and 100 then p_battery end, last_battery),
      last_status = left(p_status, 40),
      locked = coalesce(p_locked, false),
      screen_on = p_screen_on,
      device_id = coalesce(c.device_id, device_id),
      -- After an approval the phone still reports until it is really off; that must not cancel it.
      state = case when state = 'powered_off' and power_approved_at is null then 'checked_in' else state end,
      relock_requested = case when coalesce(p_locked, false) then false else relock_requested end,
      alert = case when coalesce(p_locked, false) and alert = 'not_locked' then null else alert end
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
      'power_approved', ss.state = 'powered_off' and ss.power_approved_at is not null));
end $$;

create or replace function public.nz_student_event(
  p_token text, p_type text, p_detail jsonb default '{}'::jsonb, p_battery int default null, p_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c nazaha.ctx; ss nazaha.session_students; s nazaha.sessions;
  v_at timestamptz := case when p_at between now() - interval '6 hours' and now() + interval '1 minute' then p_at else now() end;
  v_detail jsonb := nazaha.clip_detail(p_detail);
  v_client uuid;
  v_alert text; v_warning text; v_approved boolean;
begin
  c := nazaha.auth(p_token, array['student']);
  if p_type not in ('exit_attempt','power_request','power_cancel','shutdown','boot_locked',
                    'boot_unlocked','screen_off','screen_on','lock_started','lock_failed','lock_ended','permission_missing','screen_opened',
                    'screen_lit','phone_moved','camera_opened','call_connected','monitor_gap','app_covered') then
    raise exception 'NZ_BAD_EVENT' using errcode = '22023';
  end if;
  if v_detail->>'eid' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_client := (v_detail->>'eid')::uuid;
  end if;
  v_detail := v_detail - 'eid' - 'late' - 'approved';
  if now() - v_at > interval '2 minutes' then v_detail := v_detail || jsonb_build_object('late', true); end if;

  -- The exam the event belongs to: the one the student was checked in to at that moment. A clock set
  -- back must not hide an event, so without a match the current exam gets it.
  select x.* into ss from nazaha.session_students x join nazaha.sessions y on y.id = x.session_id
  where x.account_id = c.account_id and y.created_at > now() - interval '14 hours'
    and (y.status <> 'ended' or y.ended_at > v_at)
  order by (x.checked_in_at <= v_at) desc, (x.state not in ('no_device','finished')) desc, x.checked_in_at desc limit 1;
  if found then select * into s from nazaha.sessions where id = ss.session_id; end if;

  -- 60 events/min per account; a well-behaved phone sends far fewer.
  if (select count(*) from nazaha.events x where x.account_id = c.account_id and x.created_at > now() - interval '1 minute') < 60 then
    insert into nazaha.events(session_id, account_id, actor_id, type, detail, battery, source, at, client_id)
    values (ss.session_id, c.account_id, c.account_id, p_type, v_detail,
            case when p_battery between 0 and 100 then p_battery end, 'device', v_at, v_client)
    on conflict (account_id, client_id) where client_id is not null do nothing;
    -- Already received once: it must not raise an alert the proctor has settled since.
    if not found then return jsonb_build_object('ok', true, 'duplicate', true); end if;
  end if;
  if ss.session_id is null or s.status = 'ended' or ss.state in ('no_device','finished') then
    return jsonb_build_object('ok', true);
  end if;

  -- Whether switching off was approved is the server's knowledge, not the phone's claim.
  v_approved := ss.state = 'powered_off';
  v_alert := case
    when p_type = 'screen_opened' then 'screen_opened'
    when p_type = 'exit_attempt' then 'exit_attempt'
    when p_type = 'boot_unlocked' and not v_approved then 'unlocked_boot'
    when p_type in ('shutdown','boot_locked') and not v_approved
         -- An empty battery, by what the phone reported before the shutdown.
         and coalesce(ss.last_battery, 100) > 3 then 'unexpected_shutdown'
    when p_type = 'lock_failed' then 'not_locked' end;
  -- A lesser alert never replaces one the proctor has not seen to.
  if v_alert is not null and ss.alert is not null
     and nazaha.alert_weight(v_alert) < nazaha.alert_weight(ss.alert) then v_alert := null; end if;
  if p_type in ('screen_lit','phone_moved','camera_opened','call_connected','monitor_gap','app_covered')
     and s.status = 'running' and s.started_at < now() - interval '1 minute' then v_warning := p_type; end if;

  update nazaha.session_students set
    alert = coalesce(v_alert, alert), alert_at = case when v_alert is not null then v_at else alert_at end,
    warning = coalesce(v_warning, warning), warning_at = case when v_warning is not null then now() else warning_at end,
    state = case
      when p_type = 'power_request' and state = 'checked_in' then 'power_requested'
      when p_type = 'power_cancel' and state = 'power_requested' then 'checked_in'
      when p_type in ('boot_locked','boot_unlocked') and state = 'powered_off' then 'checked_in'
      else state end,
    power_approved_at = case when p_type in ('boot_locked','boot_unlocked') then null else power_approved_at end,
    last_status = case when p_type in ('screen_off','screen_on','shutdown') then p_type else last_status end,
    screen_on = case when p_type in ('screen_on','screen_opened') then true when p_type = 'screen_off' then false else screen_on end,
    last_battery = coalesce(case when p_battery between 0 and 100 then p_battery end, last_battery)
  where session_id = ss.session_id and account_id = c.account_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function nazaha.alert_weight(p text)
returns int language sql immutable set search_path = '' as $$
  select case p when 'screen_opened' then 5 when 'device_detected' then 5 when 'exit_attempt' then 4
    when 'unlocked_boot' then 3 when 'unexpected_shutdown' then 3 else 1 end
$$;
revoke all on function nazaha.alert_weight(text) from public, anon, authenticated;

-- What the beacon says about the screen counts when the phone has lost the internet.
select nazaha._patch('public.nz_ble_seen(text,uuid,jsonb)'::regprocedure,
  $a$    screen_on = (items.f & 2) = 2,
    state = case when ss.state = 'powered_off' then 'checked_in' else ss.state end$a$,
  $b$    screen_on = (items.f & 2) = 2,
    last_status = case when ss.last_heartbeat_at is null or ss.last_heartbeat_at < now() - interval '30 seconds'
                       then case when (items.f & 2) = 2 then 'screen_on' else 'screen_off' end else ss.last_status end,
    state = case when ss.state = 'powered_off' and ss.power_approved_at is null then 'checked_in' else ss.state end$b$);

-- ================================================================ hall

-- Two proctors scanning together must not hand out the same Bluetooth number.
select nazaha._patch('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)'::regprocedure,
  $a$  select coalesce(max(ble_id), 0) + 1 into v_ble$a$,
  $b$  perform 1 from nazaha.sessions where id = s.id for update;
  select coalesce(max(ble_id), 0) + 1 into v_ble$b$);
select nazaha._patch('public.nz_mark_no_device(text,uuid,text,text,text)'::regprocedure,
  $a$  select coalesce(max(ble_id), 0) + 1 into v_ble$a$,
  $b$  perform 1 from nazaha.sessions where id = s.id for update;
  select coalesce(max(ble_id), 0) + 1 into v_ble$b$);
-- Finished in one hall, or wrongly marked "no phone" in it: free to enter another.
select nazaha._patch('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)'::regprocedure,
  $a$and y.status <> 'ended' limit 1;$a$,
  $b$and y.status <> 'ended' and x.state not in ('finished','no_device') limit 1;$b$);
-- Scanning again never settles an alert; it does bring back a student who was released by mistake.
select nazaha._patch('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)'::regprocedure,
  $a$relock_requested = true, alert = null,$a$, $b$relock_requested = true, power_approved_at = null,$b$);
select nazaha._patch('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)'::regprocedure,
  $a$state in ('no_device','powered_off') then$a$, $b$state in ('no_device','powered_off','finished') then$b$);
-- Showing a medical note is always on record.
select nazaha._patch('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)'::regprocedure,
  $a$  return jsonb_build_object('account_id', a.id,$a$,
  $b$  if v_med is not null then
    insert into nazaha.events(session_id, account_id, actor_id, type, source)
    values (s.id, a.id, c.account_id, 'medical_viewed', 'proctor');
  end if;
  return jsonb_build_object('account_id', a.id,$b$);
-- The note is for whoever scanned the student in, not for anyone who typed the number.
select nazaha._patch('public.nz_medical_note(text,uuid,uuid)'::regprocedure,
  $a$where session_id = s.id and account_id = p_account_id) then$a$,
  $b$where session_id = s.id and account_id = p_account_id
                 and (c.role = 'admin' or device_id is not null)) then$b$);

create or replace function public.nz_decide(
  p_token text, p_session_id uuid, p_account_id uuid, p_decision text, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; ss nazaha.session_students; v_status text;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  select * into ss from nazaha.session_students where session_id = s.id and account_id = p_account_id for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  -- The proctor has half an hour to correct the record; after that, or once an objection was decided, it is closed.
  if s.status = 'ended' and (
       (c.role <> 'admin' and s.ended_at < now() - interval '30 minutes')
       or exists (select 1 from nazaha.appeals where session_id = s.id and account_id = p_account_id and status <> 'pending')) then
    raise exception 'NZ_SESSION_ENDED' using errcode = '55000';
  end if;
  v_status := nazaha.student_status(ss, s);

  update nazaha.session_students set
    alert = case when p_decision in ('excuse','reactivate','violation','release') then null else alert end,
    warning = case when p_decision in ('excuse','reactivate','violation','release','checked') then null else warning end,
    excused = excused or p_decision = 'excuse',
    excused_at = case when p_decision = 'excuse' then now() else excused_at end,
    violation = case p_decision when 'violation' then true when 'clear_violation' then false else violation end,
    relock_requested = case p_decision when 'reactivate' then true when 'release' then false else relock_requested end,
    power_approved_at = case when p_decision = 'approve_power' then now()
                             when p_decision in ('deny_power','reactivate','release') then null else power_approved_at end,
    state = case
      when p_decision = 'excuse' and v_status in ('offline','battery_dead') then 'powered_off'
      when p_decision = 'reactivate' and state <> 'no_device' then 'checked_in'
      when p_decision = 'approve_power' then 'powered_off'
      when p_decision = 'deny_power' and state = 'power_requested' then 'checked_in'
      -- Early release for one student (paper handed in, or a special case).
      when p_decision = 'release' then 'finished'
      else state end
  where session_id = s.id and account_id = p_account_id
    and p_decision in ('excuse','reactivate','violation','approve_power','deny_power','release','clear_violation','checked');
  if not found then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;

  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, p_account_id, c.account_id, 'decision_' || p_decision,
          jsonb_build_object('note', left(p_note, 500), 'status_before', v_status), 'proctor');
end $$;

-- A closed session is a record: seats and searches can no longer change it.
do $patch$
declare f regprocedure;
begin
  foreach f in array array['public.nz_sweep(text,uuid,uuid,text,jsonb)'::regprocedure, 'public.nz_set_seat(text,uuid,uuid,text)'::regprocedure] loop
    perform nazaha._patch(f, $a$  s := nazaha.proctor_session(c, p_session_id);$a$,
      $b$  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;$b$);
  end loop;
end $patch$;

-- An alert nobody decided on stays visible after the exam instead of turning into "clean".
select nazaha._patch('public.nz_session_state(text,uuid)'::regprocedure,
  $a$'violation', ss.violation,$a$, $b$'open_alert', ss.alert, 'violation', ss.violation,$b$);
select nazaha._patch('public.nz_admin_session_detail(text,uuid)'::regprocedure,
  $a$'violation', x.violation,$a$, $b$'open_alert', x.alert, 'violation', x.violation,$b$);

-- Joining a hall through its exam leaves a trace, like joining by code.
do $patch$
declare d text; n text;
begin
  d := pg_get_functiondef('public.nz_session_open(text,uuid,text,text,integer)'::regprocedure);
  n := regexp_replace(d, '(values \(v_id, c\.account_id\)\s+on conflict do nothing;)', '\1
      if found then
        insert into nazaha.events(session_id, actor_id, type, detail, source)
        values (v_id, c.account_id, ''proctor_joined'', jsonb_build_object(''via'', ''exam''), ''proctor'');
      end if;');
  if n = d then raise exception 'patch did not apply to nz_session_open'; end if;
  execute n;
end $patch$;

-- ================================================================ accounts

-- An admin who has not passed two-step verification acts as a plain proctor: only halls they joined.
select nazaha._patch('nazaha.auth(text,text[])'::regprocedure,
  $a$  return r;$a$,
  $b$  if r.role in ('admin','dean') and p_roles is not null and 'proctor' = any (p_roles) and not coalesce(v_mfa, false) then
    r.role := 'proctor';
  end if;
  return r;$b$);

-- Counted per account and address, so a classmate cannot lock somebody else out from another place;
-- a high total per account still stops guessing from many addresses.
create or replace function nazaha.client_ip()
returns text language plpgsql stable set search_path = '' as $$
declare h json := nullif(current_setting('request.headers', true), '')::json;
begin
  return left(coalesce(h->>'cf-connecting-ip', trim(split_part(h->>'x-forwarded-for', ',', 1))), 64);
exception when others then return null;
end $$;
revoke all on function nazaha.client_ip() from public, anon, authenticated;

create or replace function nazaha.rate_check(p_key text)
returns void language plpgsql security definer set search_path = '' as $$
declare n_here int; n_all int;
begin
  -- One attempt at a time per key, or parallel requests slip past the count.
  perform pg_advisory_xact_lock(hashtextextended(p_key, 0));
  select count(*) filter (where ip is not distinct from nazaha.client_ip()), count(*) into n_here, n_all
  from nazaha.login_attempts where key = p_key and not ok and at > now() - interval '15 minutes';
  if n_here >= 8 or n_all >= 40 then raise exception 'NZ_RATE' using errcode = '54000'; end if;
end $$;

create or replace function nazaha.rate_log(p_key text, p_ok boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into nazaha.login_attempts(key, ok, ip) values (left(p_key, 200), p_ok, nazaha.client_ip());
  -- Attempts are only needed for fifteen minutes; they contain student numbers.
  delete from nazaha.login_attempts where ctid = any (array(
    select ctid from nazaha.login_attempts where at < now() - interval '1 day' limit 50));
end $$;
create index if not exists login_attempts_at_idx on nazaha.login_attempts (at);

-- A new password ends every other sign-in.
select nazaha._patch('public.nz_change_password(text,text,text)'::regprocedure,
  $a$  return jsonb_build_object('ok', true);$a$,
  $b$  update nazaha.auth_sessions set revoked_at = now()
    where account_id = c.account_id and revoked_at is null and token_hash <> nazaha.hash_token(p_token);
  return jsonb_build_object('ok', true);$b$);
select nazaha._patch('public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)'::regprocedure,
  $a$    if not coalesce(p_active, true) then$a$,
  $b$    if not coalesce(p_active, true) or (p_password is not null and v_id <> c.account_id) then$b$);

-- A dean who lost the phone can be helped too.
select nazaha._patch('public.nz_admin_2fa_reset(text,uuid)'::regprocedure,
  $a$and role = 'admin')$a$, $b$and role in ('admin','dean'))$b$);

-- The phone names itself; nothing in that name may reach a web page as markup.
select nazaha._patch('nazaha.issue_login(uuid,jsonb)'::regprocedure,
  $a$left(p_device->>'model', 120), left(p_device->>'app_version', 40)$a$,
  $b$left(regexp_replace(p_device->>'model', '[<>"''&`]', '', 'g'), 120), left(regexp_replace(p_device->>'app_version', '[<>"''&`]', '', 'g'), 40)$b$);
update nazaha.devices set model = regexp_replace(model, '[<>"''&`]', '', 'g'), app_version = regexp_replace(app_version, '[<>"''&`]', '', 'g')
where model ~ '[<>"''&`]' or app_version ~ '[<>"''&`]';

-- Deleting an account removes what the exam record does not need, as the privacy policy says.
select nazaha._patch('public.nz_delete_account(text)'::regprocedure,
  $a$  update nazaha.auth_sessions set revoked_at = now() where account_id = c.account_id$a$,
  $b$  update nazaha.devices set model = null, app_version = null where account_id = c.account_id;
  delete from nazaha.medical_exceptions where account_id = c.account_id;
  update nazaha.auth_sessions set revoked_at = now() where account_id = c.account_id$b$);

-- ================================================================ demo

-- Old demo halls keep their proctor alive through a foreign key, so they go first.
create or replace function nazaha.purge_demo()
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from nazaha.sessions s using nazaha.institutions i
  where i.id = s.institution_id and i.code = 'demo' and s.created_at < now() - interval '2 days';
  delete from nazaha.accounts a where a.is_demo and a.created_at < now() - interval '2 days'
    and not exists (select 1 from nazaha.sessions s where s.opened_by = a.id);
exception when others then
  raise warning 'purge_demo: %', sqlerrm;
end $$;
revoke all on function nazaha.purge_demo() from public, anon, authenticated;
do $patch$
declare d text; n text;
begin
  d := pg_get_functiondef('public.nz_demo_login(text,jsonb)'::regprocedure);
  n := regexp_replace(d, '  begin\s+delete from nazaha\.accounts where is_demo.*?end;', '  perform nazaha.purge_demo();');
  if n = d then raise exception 'patch did not apply to nz_demo_login'; end if;
  execute n;
end $patch$;

-- Crash reports of one kind cannot crowd out the others.
select nazaha._patch('public.nz_client_log(text,jsonb)'::regprocedure,
  $a$>= 300 then return; end if;$a$,
  $b$>= 1000
     or (select count(*) from nazaha.client_logs where kind = p_kind and at > now() - interval '1 hour') >= 100 then return; end if;$b$);
