-- Undoes 056_previous_record.sql: the list and the profile no longer point to an earlier deleted record.

do $m$
declare d text;
begin
  d := pg_get_functiondef('public.nz_admin_find_students(text,text,text,text,integer,integer)'::regprocedure);
  if position($a$ 'previous_record', nazaha.previous_record(a),$a$ in d) = 0 then raise exception 'ROLLBACK_MISS nz_admin_find_students'; end if;
  execute replace(d, $a$ 'previous_record', nazaha.previous_record(a),$a$, '');

  d := pg_get_functiondef('public.nz_admin_student_profile(text,uuid)'::regprocedure);
  if position($a$,
      'previous_record', (select d.id from nazaha.accounts d
                          where d.id = nazaha.previous_record(a) and (v_fac is null or d.faculty = v_fac))),$a$ in d) = 0 then
    raise exception 'ROLLBACK_MISS nz_admin_student_profile';
  end if;
  execute replace(d, $a$,
      'previous_record', (select d.id from nazaha.accounts d
                          where d.id = nazaha.previous_record(a) and (v_fac is null or d.faculty = v_fac))),$a$, '),');
end $m$;

drop function nazaha.previous_record(nazaha.accounts);
drop index nazaha.accounts_deleted_number_idx;
