-- 026: staff emails are never auto-enrolled as students
-- Previously any institution account became a student, which then blocked adding it as a proctor.
-- Now only student-looking emails auto-enrol; staff get NZ_STAFF_NOT_ADDED.
-- A mistakenly created student account with no sessions is converted when added as staff.

create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path to '' as $$
declare d text;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_from in d) = 0 then raise exception 'PATCH_MISS % : %', p_fn, p_from; end if;
  execute replace(d, p_from, p_to);
end $$;

select nazaha._patch('public.nz_login_external(text,jsonb,text,text)'::regprocedure,
  $a$  if not i.ms_auto_enroll then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;$a$,
  $b$  if not i.ms_auto_enroll then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;
  -- Student heuristic: numeric local part, or a std./student./students. domain.
  if not (v_local ~ '^\d{4,12}$' or v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    raise exception 'NZ_STAFF_NOT_ADDED' using errcode = '28000';
  end if;$b$);

select nazaha._patch('public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)'::regprocedure,
  $a$  if p_id is null then
    insert into nazaha.accounts$a$,
  $b$  if p_id is null and nullif(lower(trim(p_email)),'') is not null then
    select id into v_id from nazaha.accounts
    where institution_id = c.institution_id and lower(email) = lower(trim(p_email));
    if v_id is not null then
      if exists (select 1 from nazaha.accounts where id = v_id and role = 'student')
         and not exists (select 1 from nazaha.session_students where account_id = v_id) then
        p_id := v_id;  -- convert the mistaken student account
        update nazaha.accounts set role = p_role where id = v_id;
        update nazaha.auth_sessions set revoked_at = now() where account_id = v_id and revoked_at is null;
      else
        raise exception 'NZ_EMAIL_TAKEN' using errcode = '23505';
      end if;
    end if;
    v_id := null;
  end if;
  if p_id is null then
    insert into nazaha.accounts$b$);

drop function nazaha._patch(regprocedure, text, text);
