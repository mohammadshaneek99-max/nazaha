-- 024: read-only reports and the official exam record, scoped to the caller's institution

-- Session detail gains proctors, end time and institution name for the printed record.
create or replace function public.nz_admin_session_detail(p_token text, p_session_id uuid)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v jsonb; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['admin']);
  select * into s from nazaha.sessions where id = p_session_id and institution_id = c.institution_id;
  if not found then raise exception 'NZ_NOT_FOUND'; end if;
  v := public.nz_session_state(p_token, p_session_id);
  return v || jsonb_build_object(
    'institution', (select name from nazaha.institutions where id = s.institution_id),
    'meta', jsonb_build_object('created_at', s.created_at, 'ended_at', s.ended_at, 'started_at', s.started_at,
       'course_code', (select course_code from nazaha.exams where id = s.exam_id)),
    'proctors', coalesce((
      select jsonb_agg(jsonb_build_object('full_name', a.full_name, 'university_number', a.university_number,
               'opener', a.id = s.opened_by) order by (a.id = s.opened_by) desc, a.full_name)
      from nazaha.accounts a
      where a.id = s.opened_by or a.id in (select account_id from nazaha.session_proctors where session_id = s.id)), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object('at', e.at, 'type', e.type, 'detail', e.detail, 'battery', e.battery,
        'student', st.full_name, 'student_number', st.university_number, 'actor', ac.full_name) order by e.at)
      from nazaha.events e
      left join nazaha.accounts st on st.id = e.account_id
      left join nazaha.accounts ac on ac.id = e.actor_id
      where e.session_id = p_session_id), '[]'::jsonb));
end $$;

-- Sessions (running and ended) within a date range.
create or replace function public.nz_admin_sessions(p_token text, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_from date := coalesce(p_from, current_date - 30); v_to date := coalesce(p_to, current_date);
begin
  c := nazaha.auth(p_token, array['admin']);
  if v_to < v_from or v_to - v_from > 366 then raise exception 'NZ_BAD_RANGE'; end if;
  perform nazaha.expire_sessions();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
      'created_at', s.created_at, 'started_at', s.started_at, 'ended_at', s.ended_at,
      'proctor', (select full_name from nazaha.accounts where id = s.opened_by),
      'students', (select count(*) from nazaha.session_students where session_id = s.id),
      'violations', (select count(*) from nazaha.session_students where session_id = s.id and violation),
      'excused', (select count(*) from nazaha.session_students where session_id = s.id and excused)
    ) order by s.created_at desc)
    from (select * from nazaha.sessions
          where institution_id = c.institution_id
            and (created_at at time zone 'Asia/Amman')::date between v_from and v_to
          order by created_at desc limit 500) s), '[]'::jsonb);
end $$;

-- Aggregates by faculty, course, proctor, alert type and day.
create or replace function public.nz_admin_report(p_token text, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_from date := coalesce(p_from, current_date - 30); v_to date := coalesce(p_to, current_date);
  v_alerts text[] := array['exit_attempt','screen_opened','boot_unlocked','sweep_detected','lock_failed','shutdown'];
begin
  c := nazaha.auth(p_token, array['admin']);
  if v_to < v_from or v_to - v_from > 366 then raise exception 'NZ_BAD_RANGE'; end if;
  return (
  with s as (
    select * from nazaha.sessions
    where institution_id = c.institution_id
      and (created_at at time zone 'Asia/Amman')::date between v_from and v_to),
  ss as (
    select x.*, a.faculty, s.course_name, s.opened_by, s.id sid
    from nazaha.session_students x join s on s.id = x.session_id join nazaha.accounts a on a.id = x.account_id),
  ev as (select e.* from nazaha.events e join s on s.id = e.session_id)
  select jsonb_build_object(
    'from', v_from, 'to', v_to,
    'totals', jsonb_build_object(
      'sessions', (select count(*) from s),
      'students', (select count(*) from ss),
      'violations', (select count(*) from ss where violation),
      'excused', (select count(*) from ss where excused),
      'alerts', (select count(*) from ev where type = any(v_alerts)),
      'proctors', (select count(distinct opened_by) from s)),
    'by_faculty', coalesce((select jsonb_agg(r order by (r->>'violations')::int desc, r->>'name') from (
       select jsonb_build_object('name', coalesce(nullif(faculty,''),'غير محددة'), 'students', count(*),
              'violations', count(*) filter (where violation), 'excused', count(*) filter (where excused)) r
       from ss group by coalesce(nullif(faculty,''),'غير محددة')) q), '[]'::jsonb),
    'by_course', coalesce((select jsonb_agg(r order by (r->>'violations')::int desc) from (
       select jsonb_build_object('name', coalesce(nullif(course_name,''),'بدون اسم'), 'sessions', count(distinct sid),
              'students', count(*), 'violations', count(*) filter (where violation)) r
       from ss group by coalesce(nullif(course_name,''),'بدون اسم')) q), '[]'::jsonb),
    'by_proctor', coalesce((select jsonb_agg(r order by (r->>'sessions')::int desc) from (
       select jsonb_build_object('name', a.full_name, 'sessions', count(*),
              'students', (select count(*) from ss where ss.opened_by = a.id),
              'violations', (select count(*) from ss where ss.opened_by = a.id and violation),
              'decisions', (select count(*) from ev where ev.actor_id = a.id and ev.type like 'decision_%')) r
       from s join nazaha.accounts a on a.id = s.opened_by group by a.id, a.full_name) q), '[]'::jsonb),
    'by_type', coalesce((select jsonb_object_agg(type, n) from (
       select type, count(*) n from ev where type = any(v_alerts) or type like 'decision_%' group by type) q), '{}'::jsonb),
    'by_day', coalesce((select jsonb_agg(r order by r->>'day') from (
       select jsonb_build_object('day', d, 'sessions', count(distinct sid), 'students', count(*),
              'violations', count(*) filter (where violation)) r
       from (select ss.*, (s.created_at at time zone 'Asia/Amman')::date d from ss join s on s.id = ss.sid) z group by d) q), '[]'::jsonb)
  ));
end $$;

revoke all on function public.nz_admin_sessions(text,date,date) from public;
revoke all on function public.nz_admin_report(text,date,date) from public;
grant execute on function public.nz_admin_sessions(text,date,date) to anon, authenticated;
grant execute on function public.nz_admin_report(text,date,date) to anon, authenticated;
