-- 051: what the proctor is told and what he can do when the hall does not go to plan.
-- Existing functions are edited in place, so this applies whatever earlier migrations changed around
-- the edited lines; the helper lives in pg_temp. Rollback: supabase/rollback/051_proctor.sql

create function pg_temp.nz_edit(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_from in d) = 0 then raise exception 'EDIT_MISS % : %', p_fn, left(p_from, 60); end if;
  if position(p_from in d) <> length(d) - position(reverse(p_from) in reverse(d)) - length(p_from) + 2 then
    raise exception 'EDIT_AMBIGUOUS % : %', p_fn, left(p_from, 60);
  end if;
  execute replace(d, p_from, p_to);
end $f$;

do $m$
begin
  -- ================================================================ security test mode

  -- With the mode on a silent phone looks normal. The proctor's screens say so.
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$    'server_now', now(),
    'session', jsonb_build_object($a$,
    $b$    'server_now', now(),
    'security_test', nazaha.security_test_on(s.institution_id),
    'session', jsonb_build_object($b$);
  perform pg_temp.nz_edit('public.nz_proctor_home(text)',
    $a$    'server_now', now(),
    'exams', coalesce(($a$,
    $b$    'server_now', now(),
    'security_test', nazaha.security_test_on(c.institution_id),
    'exams', coalesce(($b$);

  -- A hall that started under the strict rules keeps them until it ends.
  perform pg_temp.nz_edit('public.nz_owner_set_security_test(text,uuid,boolean)',
    $a$  perform nazaha.owner_auth(p_token);
$a$,
    $b$  perform nazaha.owner_auth(p_token);
  perform nazaha.expire_sessions();
  if coalesce(p_enabled, false) and not coalesce(nazaha.security_test_on(p_institution), false)
     and exists (select 1 from nazaha.sessions where institution_id = p_institution and status = 'running') then
    raise exception 'NZ_IN_EXAM' using errcode = '55000';
  end if;
$b$);

  -- ================================================================ proctor home

  -- An exam whose hall is already open, or already over, says so before it is tapped.
  perform pg_temp.nz_edit('public.nz_proctor_home(text)',
    $a$        'mine', e.proctor_id = c.account_id) order by e.starts_at)$a$,
    $b$        'mine', e.proctor_id = c.account_id,
        'session', (select x.status from nazaha.sessions x
                    where x.exam_id = e.id and x.institution_id = c.institution_id
                    order by (x.status <> 'ended') desc, x.created_at desc limit 1)) order by e.starts_at)$b$);

  -- A session that ended today stays within reach: its open alerts for half an hour, its summary all day.
  perform pg_temp.nz_edit('public.nz_proctor_home(text)',
    $a$      where s.status <> 'ended'
    ), '[]'::jsonb));$a$,
    $b$      where s.status <> 'ended'
    ), '[]'::jsonb),
    'ended', coalesce((
      select jsonb_agg(x.j order by x.ended_at desc)
      from (
        select s.ended_at, jsonb_build_object(
          'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'ended_at', s.ended_at,
          'decide_until', s.ended_at + interval '30 minutes',
          'open_alerts', (select count(*) from nazaha.session_students ss
                          where ss.session_id = s.id and ss.alert is not null and not ss.violation)) as j
        from nazaha.sessions s
        join nazaha.session_proctors sp on sp.session_id = s.id and sp.account_id = c.account_id
        where s.institution_id = c.institution_id and s.status = 'ended' and s.started_at is not null
          and s.ended_at > now() - interval '12 hours'
        order by s.ended_at desc limit 10
      ) x
    ), '[]'::jsonb));$b$);

  -- ================================================================ student with no phone

  -- Marking a scanned student as "no phone" is not a decision about his alert: it stays for the record.
  perform pg_temp.nz_edit('public.nz_mark_no_device(text,uuid,text,text,text)',
    $a$do update set state = 'no_device', alert = null;$a$,
    $b$do update set state = 'no_device';$b$);

  -- The app warns before it turns a monitored phone into "no phone".
  perform pg_temp.nz_edit('public.nz_find_student(text,uuid,text)',
    $a$'faculty', a.faculty);$a$,
    $b$'faculty', a.faculty,
    'state', (select x.state from nazaha.session_students x where x.session_id = s.id and x.account_id = a.id));$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

-- ================================================================ emergency

-- Fire alarm, a student taken ill, a wrong hall: every phone is let go at once and the session stays
-- open, so the exam can go on by re-scanning. Ending the session would close the record instead.
create or replace function public.nz_session_release_all(p_token text, p_session_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; v_reason text := nullif(trim(left(p_reason, 200)), ''); v_n int;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if v_reason is null then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select * into s from nazaha.sessions where id = s.id for update;
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;

  with held as (
    select ss.account_id, nazaha.student_status(ss, s) as status_before
    from nazaha.session_students ss
    where ss.session_id = s.id and ss.state not in ('finished','no_device')
    for update
  ), freed as (
    -- Same effect as releasing each student by hand: an open alert stays undecided once the exam runs.
    update nazaha.session_students x set
      state = 'finished', warning = null, relock_requested = false, power_approved_at = null,
      alert = case when s.status = 'preparing' then null else x.alert end
    from held h
    where x.session_id = s.id and x.account_id = h.account_id
    returning x.account_id, h.status_before
  )
  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  select s.id, f.account_id, c.account_id, 'decision_release',
         jsonb_build_object('note', v_reason, 'status_before', f.status_before, 'hall', true), 'proctor'
  from freed f;
  get diagnostics v_n = row_count;

  insert into nazaha.events(session_id, actor_id, type, detail, source)
  values (s.id, c.account_id, 'hall_released', jsonb_build_object('reason', v_reason, 'students', v_n), 'proctor');
  return jsonb_build_object('released', v_n);
end $$;
revoke all on function public.nz_session_release_all(text, uuid, text) from public;
grant execute on function public.nz_session_release_all(text, uuid, text) to anon, authenticated;

-- ================================================================ after the exam

-- What the proctor takes away from his own session: the numbers of the record and its verification code.
create or replace function public.nz_session_summary(p_token text, p_session_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  return jsonb_build_object(
    'server_now', now(),
    'session', jsonb_build_object(
      'id', s.id, 'status', s.status, 'course_name', s.course_name, 'hall_name', s.hall_name,
      'started_at', s.started_at, 'ended_at', s.ended_at,
      'decide_until', s.ended_at + interval '30 minutes',
      -- The record is final only after the end; before that the code would vouch for a draft.
      'verify_code', case when s.status = 'ended' then s.verify_code end),
    'counts', (
      select jsonb_build_object(
        'students', count(*),
        'with_phone', count(*) filter (where ss.state <> 'no_device'),
        'no_device', count(*) filter (where ss.state = 'no_device'),
        'violations', count(*) filter (where ss.violation),
        'excused', count(*) filter (where ss.excused and not ss.violation),
        'open_alerts', count(*) filter (where ss.alert is not null and not ss.violation))
      from nazaha.session_students ss where ss.session_id = s.id),
    'left_early', (
      select count(distinct e.account_id) from nazaha.events e
      where e.session_id = s.id and e.type = 'decision_release' and not coalesce((e.detail->>'hall')::boolean, false)),
    'hall_releases', (
      select count(*) from nazaha.events e where e.session_id = s.id and e.type = 'hall_released'),
    'extended_min', (
      select coalesce(sum((e.detail->>'minutes')::int), 0) from nazaha.events e
      where e.session_id = s.id and e.type = 'session_extended'),
    'proctors', coalesce((
      select jsonb_agg(a.full_name order by a.full_name)
      from nazaha.session_proctors sp join nazaha.accounts a on a.id = sp.account_id
      where sp.session_id = s.id and a.institution_id = s.institution_id), '[]'::jsonb));
end $$;
revoke all on function public.nz_session_summary(text, uuid) from public;
grant execute on function public.nz_session_summary(text, uuid) to anon, authenticated;
