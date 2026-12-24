-- Undoes 050_student_record.sql: the student's record goes back to listing violations without what was recorded.

CREATE OR REPLACE FUNCTION public.nz_student_record(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
                 from nazaha.appeals a where a.session_id = s.id and a.account_id = c.account_id)
    ) order by s.created_at desc)
    from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
    where ss.account_id = c.account_id and s.created_at > now() - interval '1 year'), '[]'::jsonb);
end $function$
;
