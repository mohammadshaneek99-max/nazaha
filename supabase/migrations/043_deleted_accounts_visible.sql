-- A student who deletes the account stays visible to the university, marked as deleted.
-- Before this the student vanished from the students list and the profile could not be opened,
-- so deleting the account hid a record of violations from the admin. Exam records were never removed.
-- Small edits to three functions, written as edits so they apply on 039 and on 040 alike; the helper
-- lives in pg_temp and is gone when the session ends. Rollback: supabase/rollback/043_deleted_accounts_visible.sql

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
  perform pg_temp.nz_edit('public.nz_admin_list(text,text,text,integer)',
    $a$'faculty', a.faculty, 'email', a.email, 'active', a.active, 'activated', a.password_hash is not null,
        'medical_note', m.note,$a$,
    $b$'faculty', a.faculty, 'email', a.email, 'active', a.active, 'activated', a.password_hash is not null,
        'deleted_at', a.deleted_at,
        'medical_note', m.note,$b$);
  perform pg_temp.nz_edit('public.nz_admin_list(text,text,text,integer)',
    $a$a.role = 'student' and a.deleted_at is null
        and (v_q is null$a$,
    $b$a.role = 'student'
        and (v_q is null$b$);
  perform pg_temp.nz_edit('public.nz_admin_student_profile(text,uuid)',
    $a$role = 'student' and deleted_at is null;
  if not found or (v_fac$a$,
    $b$role = 'student';
  if not found or (v_fac$b$);
  perform pg_temp.nz_edit('public.nz_admin_student_profile(text,uuid)',
    $a$'created_at', a.created_at),
    'medical',$a$,
    $b$'created_at', a.created_at, 'deleted_at', a.deleted_at),
    'medical',$b$);
  perform pg_temp.nz_edit('public.nz_admin_session_detail(text,uuid)',
    $a$  return v || jsonb_build_object(
    'scope',$a$,
    $b$  v := jsonb_set(v, '{students}', coalesce((
    select jsonb_agg(e || jsonb_build_object('deleted', exists (
             select 1 from nazaha.accounts d where d.id = (e->>'account_id')::uuid and d.deleted_at is not null)) order by o)
    from jsonb_array_elements(v->'students') with ordinality t(e, o)), '[]'::jsonb));
  return v || jsonb_build_object(
    'scope',$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);
