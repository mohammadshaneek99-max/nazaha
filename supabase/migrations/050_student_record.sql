-- 050: the student's own record says what was recorded against him. Apply after 043.
-- A violation used to reach the student as a bare flag, so an objection was written blind and the
-- registrar was asked "what did I do". `recorded` carries the alert the proctor decided on, when the
-- phone reported it, and the proctor's note. It is read from the caller's own rows only, and only for
-- an exam that has, or had, a violation. Read-only: nothing is written and no other function changes.
-- Rollback: supabase/rollback/050_student_record.sql

create or replace function public.nz_student_record(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['student']);
  perform nazaha.expire_sessions();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'session_id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name,
      'started_at', s.started_at, 'ended_at', coalesce(s.ended_at, s.ends_at), 'status', s.status,
      'violation', ss.violation, 'excused', ss.excused,
      'can_appeal', ss.violation and s.status = 'ended' and coalesce(s.ended_at, s.ends_at) > now() - interval '14 days'
                    and not exists (select 1 from nazaha.appeals a where a.session_id = s.id and a.account_id = c.account_id),
      'appeal', (select jsonb_build_object('status', a.status, 'text', a.text, 'decision_note', a.decision_note,
                   'created_at', a.created_at, 'decided_at', a.decided_at)
                 from nazaha.appeals a where a.session_id = s.id and a.account_id = c.account_id),
      -- Kept after an objection is decided, so its answer can still be read next to what it was about.
      'recorded', case when ss.violation
                         or exists (select 1 from nazaha.appeals a where a.session_id = s.id and a.account_id = c.account_id)
                  then (
        select jsonb_build_object(
          'reason', d.detail->>'status_before',
          -- The phone's report behind the alert; an alert the server worked out has only the decision time.
          'at', coalesce((select max(e.at) from nazaha.events e
                          where e.session_id = s.id and e.account_id = c.account_id and e.source = 'device'
                            and e.at <= d.at
                            and e.type = any (case d.detail->>'status_before'
                                  when 'unlocked_boot' then array['boot_unlocked']
                                  when 'unexpected_shutdown' then array['shutdown','boot_locked']
                                  when 'not_locked' then array['lock_failed']
                                  else array[d.detail->>'status_before'] end)), d.at),
          'decided_at', d.at,
          'note', nullif(btrim(d.detail->>'note'), ''))
        from nazaha.events d
        where d.session_id = s.id and d.account_id = c.account_id and d.type = 'decision_violation'
        order by d.at desc, d.id desc limit 1) end
    ) order by s.created_at desc)
    from nazaha.session_students ss
    join nazaha.sessions s on s.id = ss.session_id and s.institution_id = c.institution_id
    where ss.account_id = c.account_id and s.created_at > now() - interval '1 year'), '[]'::jsonb);
end $$;
