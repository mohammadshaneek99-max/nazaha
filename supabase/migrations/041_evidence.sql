-- 041: what the record says when a phone reports late, twice, or not at all. Apply after 040.

create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path = '' as $f$
declare v text := pg_get_functiondef(p_fn);
begin
  if position(p_to in v) > 0 then return; end if;
  if (length(v) - length(replace(v, p_from, ''))) <> length(p_from) then
    raise exception 'patch of % does not match exactly once: %', p_fn, left(p_from, 80);
  end if;
  execute replace(v, p_from, p_to);
end $f$;

-- ================================================================ events

-- An event the phone kept for more than six hours belongs to no current exam: stored, without an alert.
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamptz)',
  $a$  v_alert text; v_warning text; v_approved boolean;$a$,
  $b$  v_alert text; v_warning text; v_approved boolean;
  v_stale boolean := coalesce(p_at < now() - interval '6 hours', false);$b$);
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamptz)',
  $a$  if now() - v_at > interval '2 minutes' then v_detail$a$,
  $b$  if v_stale then v_detail := v_detail || jsonb_build_object('phone_time', p_at); end if;
  if v_stale or now() - v_at > interval '2 minutes' then v_detail$b$);
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamptz)',
  $a$  where x.account_id = c.account_id and (y.status <> 'ended' or y.ended_at > v_at)$a$,
  $b$  where x.account_id = c.account_id and not v_stale and (y.status <> 'ended' or y.ended_at > v_at)$b$);

-- Over the limit the event used to be dropped while the phone was told it had arrived. PT429 answers
-- "too many requests" and the phone keeps the event for its next attempt.
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamptz)',
  $a$  -- 60 events/min per account; a well-behaved phone sends far fewer.
  if (select count(*) from nazaha.events x where x.account_id = c.account_id and x.created_at > now() - interval '1 minute') < 60 then
    insert$a$,
  $b$  -- Room for the full queue of a phone that was offline for the whole exam.
  if (select count(*) from nazaha.events x where x.account_id = c.account_id and x.created_at > now() - interval '1 minute') >= 240 then
    raise exception 'too many events' using errcode = 'PT429';
  else
    insert$b$);

-- An event from exam time that arrives after the end still marks the record, unless an objection was decided.
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamptz)',
  $a$  if ss.session_id is null or s.status = 'ended' or ss.state in ('no_device','finished') then
    return jsonb_build_object('ok', true);
  end if;$a$,
  $b$  if ss.session_id is null or ss.state in ('no_device','finished') then
    return jsonb_build_object('ok', true);
  end if;
  if s.status = 'ended' then
    if p_type in ('screen_opened','exit_attempt') and ss.alert is null and not ss.violation
       and v_at between greatest(s.started_at, ss.checked_in_at) and s.ended_at
       and not exists (select 1 from nazaha.appeals x where x.session_id = s.id and x.account_id = c.account_id and x.status <> 'pending') then
      update nazaha.session_students set alert = p_type, alert_at = v_at
      where session_id = s.id and account_id = c.account_id;
    end if;
    return jsonb_build_object('ok', true);
  end if;$b$);

-- Some phones announce one start-up twice. The first report decides; its echo raises nothing.
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamptz)',
  $a$  v_approved := ss.state = 'powered_off';$a$,
  $b$  v_approved := ss.state = 'powered_off'
    or (p_type in ('boot_locked','boot_unlocked') and 1 < (
      select count(*) from nazaha.events x where x.session_id = ss.session_id and x.account_id = c.account_id
        and x.type in ('boot_locked','boot_unlocked') -- this one is stored already
        and x.at between v_at - interval '2 minutes' and v_at + interval '2 minutes'));$b$);

-- ================================================================ decisions

-- "Checked on him" now also settles a phone that is merely silent, for ten minutes.
select nazaha._patch('public.nz_decide(text,uuid,uuid,text,text)',
  $a$excused_at = case when p_decision = 'excuse' then$a$, $b$excused_at = case when p_decision in ('excuse','checked') then$b$);
select nazaha._patch('nazaha.student_status(nazaha.session_students,nazaha.sessions)',
  $a$v_excused boolean := ss.excused and ss.excused_at >$a$, $b$v_excused boolean := ss.excused_at is not null and ss.excused_at >$b$);

-- Sending a student out is not a decision about the alert: it stays on the record until somebody makes one.
select nazaha._patch('public.nz_decide(text,uuid,uuid,text,text)',
  $a$    alert = case when p_decision in ('excuse','reactivate','violation','release') then null else alert end,$a$,
  $b$    alert = case when p_decision in ('excuse','reactivate','violation') or (p_decision = 'release' and s.status = 'preparing') then null else alert end,$b$);

-- ================================================================ silence

-- A phone that says nothing for three minutes leaves a line in the record, not an accusation.
create or replace function nazaha.log_silence(ss nazaha.session_students, s nazaha.sessions, p_until timestamptz, p_to_end boolean)
returns void language plpgsql set search_path = '' as $$
declare v_since timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at, s.started_at, ss.checked_in_at);
begin
  if s.started_at is null or ss.state not in ('checked_in','power_requested')
     or p_until - v_since < interval '3 minutes'
     or nazaha.security_test_on(s.institution_id)
     or exists (select 1 from nazaha.accounts where id = ss.account_id and is_demo) then return; end if;
  insert into nazaha.events(session_id, account_id, type, detail, source, at)
  values (s.id, ss.account_id, 'monitor_gap',
          jsonb_build_object('seconds', extract(epoch from p_until - v_since)::int, 'to_end', p_to_end), 'system', p_until);
end $$;
revoke all on function nazaha.log_silence(nazaha.session_students, nazaha.sessions, timestamptz, boolean) from public;

select nazaha._patch('public.nz_student_state(text,integer,text,boolean,boolean)',
  $a$  if s.status <> 'ended' and ss.state <> 'no_device' then
    update$a$,
  $b$  if s.status = 'running' then perform nazaha.log_silence(ss, s, now(), false); end if;
  if s.status <> 'ended' and ss.state <> 'no_device' then
    update$b$);

create or replace function nazaha.tg_session_ended() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform nazaha.log_silence(x, new, new.ended_at, true) from nazaha.session_students x where x.session_id = new.id;
  return null;
end $$;
revoke all on function nazaha.tg_session_ended() from public;
drop trigger if exists session_ended on nazaha.sessions;
create trigger session_ended after update of status on nazaha.sessions
  for each row when (old.status = 'running' and new.status = 'ended') execute function nazaha.tg_session_ended();

-- ================================================================ before the start

-- Students wait with their phones for some minutes between the scan and the start. A phone unlocked
-- then stays in the timeline, but the exam begins without an alert that nobody could have earned yet.
create or replace function nazaha.tg_session_started() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update nazaha.session_students set alert = null, alert_at = null
  where session_id = new.id and not violation and alert in ('screen_opened','exit_attempt','not_locked');
  return null;
end $$;
revoke all on function nazaha.tg_session_started() from public;
drop trigger if exists session_started on nazaha.sessions;
create trigger session_started after update of status on nazaha.sessions
  for each row when (old.status = 'preparing' and new.status = 'running') execute function nazaha.tg_session_started();

-- ================================================================ panel and app

-- The activity log left out the main alert.
select nazaha._patch('public.nz_admin_list(text,text,text,integer)',
  $a$e.type in ('exit_attempt','boot_unlocked'$a$, $b$e.type in ('screen_opened','exit_attempt','boot_unlocked'$b$);

-- The app tells a student whose university signs in with Microsoft to do so, instead of offering a password.
create or replace function public.nz_app_config()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'microsoft', coalesce((select value from nazaha.app_config where key = 'microsoft'), jsonb_build_object('enabled', false)),
    'demo_button', coalesce((select (value->>'enabled')::boolean from nazaha.app_config where key = 'demo_button'), false),
    'universities', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'login', login_method) order by name)
                              from nazaha.institutions where code <> 'demo'), '[]'::jsonb))
$$;

drop function nazaha._patch(regprocedure, text, text);
