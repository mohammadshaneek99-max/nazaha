-- Undoes 052_performance.sql: the two functions return to their definitions as of 043.

create or replace function nazaha.expire_sessions() returns void
language sql security definer set search_path = '' as $$
  update nazaha.sessions set status = 'ended', ended_at = ends_at
  where status = 'running' and ends_at < now();
  update nazaha.sessions set status = 'ended', ended_at = now()
  where status = 'preparing' and created_at < now() - interval '12 hours';
$$;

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
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$'[]'::jsonb),
         count(*) filter (where x.rank = 0), count(*) filter (where x.status in ('locked','asleep','ready'))
    into v_students, v_red, v_locked
  from (
    select nazaha.status_rank(t.status) as rank, t.status, ss.seat,$a$,
    $b$'[]'::jsonb) into v_students
  from (
    select nazaha.status_rank(nazaha.student_status(ss, s)) as rank, ss.seat,$b$);
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$where d.id = ss.device_id), 'status', t.status,$a$,
    $b$where d.id = ss.device_id), 'status', nazaha.student_status(ss, s),$b$);
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$join nazaha.accounts a on a.id = ss.account_id
    -- One status per student, reused for the order, the list and the counts.
    cross join lateral (select nazaha.student_status(ss, s) as status offset 0) t
    where ss.session_id = s.id
  ) x;$a$,
    $b$join nazaha.accounts a on a.id = ss.account_id
    where ss.session_id = s.id
  ) x;$b$);
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$'red', v_red, 'locked', v_locked));$a$,
    $b$'red', (select count(*) from jsonb_array_elements(v_students) e where nazaha.status_rank(e->>'status') = 0),
      'locked', (select count(*) from jsonb_array_elements(v_students) e where e->>'status' in ('locked','asleep','ready'))));$b$);
  -- Last: each edit is compiled, and the variables must exist until nothing uses them.
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$s nazaha.sessions; v_students jsonb; v_red bigint; v_locked bigint;
begin$a$,
    $b$s nazaha.sessions; v_students jsonb;
begin$b$);
end $m$;

notify pgrst, 'reload schema';
