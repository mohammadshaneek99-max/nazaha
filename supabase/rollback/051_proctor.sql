-- Undoes 051_proctor.sql: the proctor is no longer told about security test mode, the mode can be
-- switched on during a running exam again, and the hall release and the summary are removed.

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
  perform pg_temp.nz_edit('public.nz_find_student(text,uuid,text)',
    $a$'faculty', a.faculty,
    'state', (select x.state from nazaha.session_students x where x.session_id = s.id and x.account_id = a.id));$a$,
    $b$'faculty', a.faculty);$b$);
  perform pg_temp.nz_edit('public.nz_mark_no_device(text,uuid,text,text,text)',
    $a$do update set state = 'no_device';$a$,
    $b$do update set state = 'no_device', alert = null;$b$);
  perform pg_temp.nz_edit('public.nz_proctor_home(text)',
    $a$      where s.status <> 'ended'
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
    ), '[]'::jsonb));$a$,
    $b$      where s.status <> 'ended'
    ), '[]'::jsonb));$b$);
  perform pg_temp.nz_edit('public.nz_proctor_home(text)',
    $a$        'mine', e.proctor_id = c.account_id,
        'session', (select x.status from nazaha.sessions x
                    where x.exam_id = e.id and x.institution_id = c.institution_id
                    order by (x.status <> 'ended') desc, x.created_at desc limit 1)) order by e.starts_at)$a$,
    $b$        'mine', e.proctor_id = c.account_id) order by e.starts_at)$b$);
  perform pg_temp.nz_edit('public.nz_owner_set_security_test(text,uuid,boolean)',
    $a$  perform nazaha.owner_auth(p_token);
  perform nazaha.expire_sessions();
  if coalesce(p_enabled, false) and not coalesce(nazaha.security_test_on(p_institution), false)
     and exists (select 1 from nazaha.sessions where institution_id = p_institution and status = 'running') then
    raise exception 'NZ_IN_EXAM' using errcode = '55000';
  end if;
$a$,
    $b$  perform nazaha.owner_auth(p_token);
$b$);
  perform pg_temp.nz_edit('public.nz_proctor_home(text)',
    $a$    'server_now', now(),
    'security_test', nazaha.security_test_on(c.institution_id),
    'exams', coalesce(($a$,
    $b$    'server_now', now(),
    'exams', coalesce(($b$);
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$    'server_now', now(),
    'security_test', nazaha.security_test_on(s.institution_id),
    'session', jsonb_build_object($a$,
    $b$    'server_now', now(),
    'session', jsonb_build_object($b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

drop function public.nz_session_release_all(text, uuid, text);
drop function public.nz_session_summary(text, uuid);
