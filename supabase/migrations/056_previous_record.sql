-- A student who deleted the account and enrolled again has two records under one university number
-- (possible since 053). The students list and the profile now point from a record to the deleted one
-- before it, so the university sees that an earlier exam record exists.
-- Rollback: supabase/rollback/056_previous_record.sql

-- Deleted records are looked up by number; the unique index only covers the live ones.
create index accounts_deleted_number_idx on nazaha.accounts (institution_id, university_number)
  where deleted_at is not null;

-- The newest deleted record of the same university with the same number, older than this one.
create function nazaha.previous_record(a nazaha.accounts) returns uuid
language sql stable set search_path = '' as $$
  select d.id from nazaha.accounts d
  where d.institution_id = a.institution_id and d.university_number = a.university_number
    and d.role = 'student' and d.deleted_at is not null and d.id <> a.id and d.created_at < a.created_at
  order by d.created_at desc limit 1
$$;
revoke all on function nazaha.previous_record(nazaha.accounts) from public, anon, authenticated;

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
  perform pg_temp.nz_edit('public.nz_admin_find_students(text,text,text,text,integer,integer)',
    $a$'active', a.active, 'deleted_at', a.deleted_at,$a$,
    $b$'active', a.active, 'deleted_at', a.deleted_at, 'previous_record', nazaha.previous_record(a),$b$);
  -- A faculty dean is pointed only to a record he may open.
  perform pg_temp.nz_edit('public.nz_admin_student_profile(text,uuid)',
    $a$'created_at', a.created_at, 'deleted_at', a.deleted_at),$a$,
    $b$'created_at', a.created_at, 'deleted_at', a.deleted_at,
      'previous_record', (select d.id from nazaha.accounts d
                          where d.id = nazaha.previous_record(a) and (v_fac is null or d.faculty = v_fac))),$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);
