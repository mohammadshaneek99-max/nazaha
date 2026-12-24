-- Undoes 048_admin_panel.sql: the new panel functions and the device index go, the staff form converts a
-- student by email again without asking, and the two edited functions return to their earlier text.

drop function public.nz_admin_institution(text);
drop function public.nz_admin_find_students(text, text, text, text, int, int);
drop function public.nz_admin_find_sessions(text, date, date, text, boolean, int, int);
drop function public.nz_admin_find_exams(text, date, date, text, int, int);
drop function public.nz_admin_exam_conflicts(text, uuid, text, timestamptz, int);
drop function public.nz_admin_actions(text, date, date, int, int);
drop function public.nz_admin_import_staff(text, jsonb);
drop function nazaha.search_words(text);
drop function nazaha.plain_text(text);
drop index nazaha.devices_account_all_idx;

drop function public.nz_admin_upsert_staff(text, uuid, text, text, text, text, boolean, text, text, boolean);
CREATE OR REPLACE FUNCTION public.nz_admin_upsert_staff(p_token text, p_id uuid, p_full_name text, p_email text, p_number text, p_role text DEFAULT 'proctor'::text, p_active boolean DEFAULT true, p_password text DEFAULT NULL::text, p_faculty text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c nazaha.ctx; v_id uuid;
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  if p_role not in ('proctor','admin','dean') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if p_role = 'dean' and nullif(trim(coalesce(p_faculty, (select faculty from nazaha.accounts where id = p_id))),'') is null then
    raise exception 'NZ_FACULTY_REQUIRED' using errcode = '22023';
  end if;
  if p_password is not null and length(p_password) < 8 then
    raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023';
  end if;
  if p_id = c.account_id and (not p_active or p_role <> 'admin') then
    raise exception 'NZ_SELF_LOCKOUT' using errcode = '55000';
  end if;
  if p_id is null and nullif(lower(trim(p_email)),'') is not null then
    select id into v_id from nazaha.accounts
    where institution_id = c.institution_id and lower(email) = lower(trim(p_email));
    if v_id is not null then
      if exists (select 1 from nazaha.accounts where id = v_id and (role = 'student' or deleted_at is not null))
         and not exists (select 1 from nazaha.session_students where account_id = v_id) then
        p_id := v_id;
        update nazaha.accounts set role = p_role, deleted_at = null where id = v_id;
        update nazaha.auth_sessions set revoked_at = now() where account_id = v_id and revoked_at is null;
      else
        raise exception 'NZ_EMAIL_TAKEN' using errcode = '23505';
      end if;
    end if;
    v_id := null;
  end if;
  if exists (select 1 from nazaha.accounts where institution_id = c.institution_id and id is distinct from p_id
             and lower(email) = lower(trim(p_email))) then
    raise exception 'NZ_EMAIL_TAKEN' using errcode = '23505';
  end if;
  if exists (select 1 from nazaha.accounts where institution_id = c.institution_id and id is distinct from p_id
             and university_number = trim(p_number)) then
    raise exception 'NZ_NUMBER_TAKEN' using errcode = '23505';
  end if;
  if p_id is null then
    insert into nazaha.accounts(institution_id, role, full_name, email, university_number, faculty, active, password_hash)
    values (c.institution_id, p_role, trim(p_full_name), nullif(lower(trim(p_email)),''),
            nullif(trim(p_number),''), p_faculty, coalesce(p_active, true),
            case when p_password is null then null else extensions.crypt(p_password, extensions.gen_salt('bf', 10)) end)
    returning id into v_id;
  else
    update nazaha.accounts set
      full_name = coalesce(nullif(trim(p_full_name),''), full_name),
      email = coalesce(nullif(lower(trim(p_email)),''), email),
      university_number = coalesce(nullif(trim(p_number),''), university_number),
      faculty = coalesce(p_faculty, faculty),
      role = p_role, active = coalesce(p_active, active),
      password_hash = case when p_password is null then password_hash
                           else extensions.crypt(p_password, extensions.gen_salt('bf', 10)) end,
      updated_at = now()
    where id = p_id and institution_id = c.institution_id and role in ('proctor','admin','dean')
    returning id into v_id;
    if v_id is null then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
    if not coalesce(p_active, true) or (p_password is not null and v_id <> c.account_id) then
      update nazaha.auth_sessions set revoked_at = now() where account_id = v_id and revoked_at is null;
    end if;
  end if;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (v_id, c.account_id, 'staff_saved', jsonb_build_object('role', p_role, 'active', p_active), 'admin');
  return jsonb_build_object('id', v_id);
end $function$;
revoke all on function public.nz_admin_upsert_staff(text, uuid, text, text, text, text, boolean, text, text) from public;
grant execute on function public.nz_admin_upsert_staff(text, uuid, text, text, text, text, boolean, text, text) to anon, authenticated, service_role;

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
  -- Uses of the variable go before its declaration, so each step still compiles.
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$'email_taken', v_taken, 'skipped', v_skipped);$a$,
    $b$'email_taken', v_taken);$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$elsif v_ins is not null then n_upd := n_upd + 1; else v_skipped := v_skipped || to_jsonb(v_num); end if;$a$,
    $b$elsif v_ins is not null then n_upd := n_upd + 1; end if;$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$v_num text; v_email text; v_other nazaha.accounts; v_skipped jsonb := '[]'::jsonb;$a$,
    $b$v_num text; v_email text; v_other nazaha.accounts;$b$);
  perform pg_temp.nz_edit('public.nz_admin_student_profile(text,uuid)',
    $a$jsonb_agg(jsonb_build_object('id', d.id, 'platform', d.platform, 'model', d.model,$a$,
    $b$jsonb_agg(jsonb_build_object('platform', d.platform, 'model', d.model,$b$);
end $m$;
