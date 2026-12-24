-- University panel: lists that search and page on the server, a truthful "signed in to the app" state,
-- staff import, the admin-actions log, and warnings before an exam is saved into a taken hall.
-- The older list functions (nz_admin_list, nz_admin_sessions) are left as they are, so a panel page
-- loaded before this migration keeps working until it is reloaded.
-- Rollback: supabase/rollback/048_admin_panel.sql

-- One spelling for search: hamza forms, alef maqsura, ta marbuta, Arabic and Persian digits; diacritics dropped.
create function nazaha.plain_text(p_text text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select translate(lower(coalesce(p_text, '')),
    U&'\0623\0625\0622\0649\0629\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669\06F0\06F1\06F2\06F3\06F4\06F5\06F6\06F7\06F8\06F9\064B\064C\064D\064E\064F\0650\0651\0652\0640',
    U&'\0627\0627\0627\064A\0647' || '01234567890123456789')
$$;
revoke all on function nazaha.plain_text(text) from public;

-- A query becomes one LIKE pattern per word; a row matches when it contains every word.
create function nazaha.search_words(p_query text) returns text[]
language sql immutable parallel safe set search_path = '' as $$
  select coalesce(array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'), '{}')
  from regexp_split_to_table(nazaha.plain_text(p_query), '\s+') w where w <> ''
$$;
revoke all on function nazaha.search_words(text) from public;

-- What the panel needs to know about its own university: how students sign in, and which faculties exist.
create function public.nz_admin_institution(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_fac text; i nazaha.institutions;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  select * into i from nazaha.institutions where id = c.institution_id;
  return jsonb_build_object(
    'name', i.name,
    'uses_codes', i.login_method = 'password',
    'email_domains', case when v_fac is null then
      to_jsonb(array(select distinct lower(d) from unnest(i.ms_domains || i.email_domain) d where nullif(trim(d), '') is not null)) end,
    'security_test', nazaha.security_test_on(i.id),
    'faculties', coalesce((
      select jsonb_agg(jsonb_build_object('name', f.faculty, 'students', f.n) order by f.faculty)
      from (select a.faculty, count(*) n from nazaha.accounts a
            where a.institution_id = c.institution_id and a.role = 'student' and a.deleted_at is null
              and nullif(trim(a.faculty), '') is not null and (v_fac is null or a.faculty = v_fac)
            group by a.faculty) f), '[]'::jsonb));
end $$;

-- "Signed in to the app" means the account ever registered a phone, revoked or not; the existing index
-- covers live devices only, and without this one each listed student costs a scan of the devices table.
create index devices_account_all_idx on nazaha.devices (account_id);

create function public.nz_admin_find_students(p_token text, p_query text default null, p_faculty text default null,
  p_state text default null, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_words text[] := nazaha.search_words(p_query); v_fac text := nullif(trim(p_faculty), '');
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 200); v_off int := greatest(coalesce(p_offset, 0), 0); v_out jsonb;
begin
  c := nazaha.auth(p_token, array['admin']);
  if p_state is not null and p_state not in ('signed_in','not_signed_in') then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  with hit as materialized (
    select a.id, a.university_number
    from nazaha.accounts a
    where a.institution_id = c.institution_id and a.role = 'student'
      and (v_fac is null or a.faculty = v_fac)
      and (p_state is null or (p_state = 'signed_in') = exists (
             select 1 from nazaha.devices d where d.account_id = a.id and d.platform <> 'web'))
      and (v_words = '{}' or nazaha.plain_text(concat_ws(' ', a.full_name, a.university_number, a.email, a.faculty)) like all (v_words))
  )
  select jsonb_build_object('total', (select count(*) from hit), 'rows', coalesce((
    select jsonb_agg(jsonb_build_object('id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
        'faculty', a.faculty, 'email', a.email, 'active', a.active, 'deleted_at', a.deleted_at,
        'activated', a.password_hash is not null,
        'signed_in', exists (select 1 from nazaha.devices d where d.account_id = a.id and d.platform <> 'web'),
        'medical_note', m.note, 'medical_until', m.valid_until) order by a.university_number)
    from (select id from hit order by university_number limit v_lim offset v_off) t
    join nazaha.accounts a on a.id = t.id
    left join nazaha.medical_exceptions m on m.account_id = a.id), '[]'::jsonb)) into v_out;
  return v_out;
end $$;

create function public.nz_admin_find_sessions(p_token text, p_from date, p_to date, p_query text default null,
  p_violations boolean default false, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_fac text; v_words text[] := nazaha.search_words(p_query);
  v_from date := coalesce(p_from, (now() at time zone 'Asia/Amman')::date - 30); v_to date := coalesce(p_to, (now() at time zone 'Asia/Amman')::date);
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 200); v_off int := greatest(coalesce(p_offset, 0), 0); v_out jsonb;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  if v_to < v_from or v_to - v_from > 366 then raise exception 'NZ_BAD_RANGE'; end if;
  perform nazaha.expire_sessions();
  with hit as materialized (
    select s.id, s.course_name, s.hall_name, s.status, s.created_at, s.started_at, s.ended_at,
      p.full_name as proctor, k.students, k.violations, k.excused
    from nazaha.sessions s
    left join nazaha.accounts p on p.id = s.opened_by
    cross join lateral (
      select count(*) students, count(*) filter (where x.violation) violations, count(*) filter (where x.excused) excused
      from nazaha.session_students x join nazaha.accounts a on a.id = x.account_id
      where x.session_id = s.id and (v_fac is null or a.faculty = v_fac)) k
    where s.institution_id = c.institution_id
      and s.created_at >= v_from::timestamp at time zone 'Asia/Amman'
      and s.created_at < (v_to + 1)::timestamp at time zone 'Asia/Amman'
      and (v_fac is null or k.students > 0)
      and (not coalesce(p_violations, false) or k.violations > 0)
      and (v_words = '{}' or nazaha.plain_text(concat_ws(' ', s.course_name, s.hall_name, p.full_name)) like all (v_words))
  )
  select jsonb_build_object('total', (select count(*) from hit), 'rows', coalesce((
    select jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id)
    from (select * from hit order by created_at desc, id limit v_lim offset v_off) t), '[]'::jsonb)) into v_out;
  return v_out;
end $$;

-- Scheduled exams from a day onward (today when no day is given), soonest first.
create function public.nz_admin_find_exams(p_token text, p_from date default null, p_to date default null,
  p_query text default null, p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_words text[] := nazaha.search_words(p_query);
  v_from date := coalesce(p_from, (now() at time zone 'Asia/Amman')::date);
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 200); v_off int := greatest(coalesce(p_offset, 0), 0); v_out jsonb;
begin
  c := nazaha.auth(p_token, array['admin']);
  if p_to < v_from then raise exception 'NZ_BAD_RANGE'; end if;
  with hit as materialized (
    select e.id, e.course_name, e.course_code, h.name as hall_name, e.starts_at, e.duration_min,
      e.proctor_id, p.full_name as proctor_name
    from nazaha.exams e
    left join nazaha.halls h on h.id = e.hall_id
    left join nazaha.accounts p on p.id = e.proctor_id
    where e.institution_id = c.institution_id
      and (e.starts_at is null or (e.starts_at >= v_from::timestamp at time zone 'Asia/Amman'
           and (p_to is null or e.starts_at < (p_to + 1)::timestamp at time zone 'Asia/Amman')))
      and (v_words = '{}' or nazaha.plain_text(concat_ws(' ', e.course_name, e.course_code, h.name, p.full_name)) like all (v_words))
  )
  select jsonb_build_object('total', (select count(*) from hit), 'rows', coalesce((
    select jsonb_agg(to_jsonb(t) order by t.starts_at nulls last, t.id)
    from (select * from hit order by starts_at nulls last, id limit v_lim offset v_off) t), '[]'::jsonb)) into v_out;
  return v_out;
end $$;

-- Asked before an exam is saved: who already holds the hall at that time, and halls spelt almost the same.
create function public.nz_admin_exam_conflicts(p_token text, p_id uuid, p_hall_name text,
  p_starts_at timestamptz, p_duration_min int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_name text := trim(coalesce(p_hall_name, ''));
  v_key text := replace(nazaha.plain_text(p_hall_name), ' ', '');
  v_end timestamptz := p_starts_at + make_interval(mins => coalesce(p_duration_min, 60));
begin
  c := nazaha.auth(p_token, array['admin']);
  if v_key = '' then return jsonb_build_object('clashes', '[]'::jsonb, 'similar_halls', '[]'::jsonb); end if;
  return jsonb_build_object(
    'clashes', coalesce((
      select jsonb_agg(jsonb_build_object('id', e.id, 'course_name', e.course_name, 'hall_name', h.name,
               'starts_at', e.starts_at, 'duration_min', e.duration_min) order by e.starts_at)
      from nazaha.exams e join nazaha.halls h on h.id = e.hall_id
      where e.institution_id = c.institution_id and e.id is distinct from p_id
        and replace(nazaha.plain_text(h.name), ' ', '') = v_key
        and e.starts_at < v_end and e.starts_at + make_interval(mins => e.duration_min) > p_starts_at), '[]'::jsonb),
    'similar_halls', coalesce((
      select jsonb_agg(h.name order by h.name) from nazaha.halls h
      where h.institution_id = c.institution_id and h.name <> v_name
        and replace(nazaha.plain_text(h.name), ' ', '') = v_key), '[]'::jsonb));
end $$;

-- What admins did in the panel: imports, staff changes, codes, resets, device sign-outs, panel sign-ins.
-- A faculty dean sees his own actions and those on students of his faculty.
create function public.nz_admin_actions(p_token text, p_from date default null, p_to date default null,
  p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_fac text;
  v_to date := coalesce(p_to, (now() at time zone 'Asia/Amman')::date); v_from date := coalesce(p_from, v_to - 30);
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 1000); v_off int := greatest(coalesce(p_offset, 0), 0); v_out jsonb;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  if v_to < v_from or v_to - v_from > 366 then raise exception 'NZ_BAD_RANGE'; end if;
  with staff as materialized (
    select id, full_name from nazaha.accounts where institution_id = c.institution_id and role <> 'student'
  ), hit as materialized (
    select e.id, e.at, e.type, ac.full_name as actor, e.actor_id,
      coalesce(e.account_id, dv.account_id) as subject_id,
      e.detail - 'device_id' - 'model' as detail
    from nazaha.events e
    left join staff ac on ac.id = e.actor_id
    left join nazaha.devices dv on e.type = 'device_revoked' and dv.id = (e.detail->>'device_id')::uuid
    where e.session_id is null
      and e.at >= v_from::timestamp at time zone 'Asia/Amman' and e.at < (v_to + 1)::timestamp at time zone 'Asia/Amman'
      and ((ac.id is not null and (e.source = 'admin' or (e.type = 'login' and e.detail->>'platform' = 'web')))
        or (e.type = 'admin_added_by_owner' and e.account_id in (select id from staff)))
  ), seen as materialized (
    select h.id, h.at, h.type, h.actor, h.detail,
      case when h.subject_id is distinct from h.actor_id then su.full_name end as subject,
      case when h.subject_id is distinct from h.actor_id then su.university_number end as subject_number
    from hit h
    left join nazaha.accounts su on su.id = h.subject_id and su.institution_id = c.institution_id
    where v_fac is null or h.actor_id = c.account_id or (su.role = 'student' and su.faculty = v_fac)
  )
  select jsonb_build_object('total', (select count(*) from seen), 'rows', coalesce((
    select jsonb_agg(to_jsonb(t) - 'id' order by t.at desc, t.id desc)
    from (select * from seen order by at desc, id desc limit v_lim offset v_off) t), '[]'::jsonb)) into v_out;
  return v_out;
end $$;

-- Staff from a file. Deliberately narrower than the one-by-one form: it never creates an admin, never changes
-- a role or a password, never touches a student; each such row comes back in "skipped" with the reason.
create function public.nz_admin_import_staff(p_token text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; r jsonb; n_new int := 0; n_upd int := 0; v_skipped jsonb := '[]'::jsonb; v_why text;
  v_name text; v_email text; v_num text; v_role text; v_fac text; v_other nazaha.accounts;
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_name := trim(coalesce(r->>'name', ''));
    v_email := nullif(lower(trim(r->>'email')), '');
    v_num := nullif(trim(r->>'number'), '');
    v_role := coalesce(nullif(lower(trim(r->>'role')), ''), 'proctor');
    v_fac := nullif(trim(r->>'faculty'), '');
    v_other := null;
    if v_email is not null then
      select * into v_other from nazaha.accounts where institution_id = c.institution_id and lower(email) = v_email;
    end if;
    v_why := case
      when v_name = '' or v_email is null then 'incomplete'
      when v_role = 'admin' then 'admin_role'
      when v_role not in ('proctor','dean') then 'bad_role'
      when v_role = 'dean' and v_fac is null then 'no_faculty'
      when v_other.role = 'student' then 'student'
      when v_other.deleted_at is not null then 'deleted'
      when v_num is not null and exists (select 1 from nazaha.accounts where institution_id = c.institution_id
             and university_number = v_num and id is distinct from v_other.id) then 'number_taken'
    end;
    if v_why is not null then
      v_skipped := v_skipped || jsonb_build_object('who', coalesce(v_email, nullif(v_name, ''), v_num), 'why', v_why);
    elsif v_other.id is not null then
      update nazaha.accounts set full_name = v_name, university_number = coalesce(v_num, university_number),
        faculty = case when role = 'dean' then coalesce(v_fac, faculty) else faculty end, updated_at = now()
      where id = v_other.id;
      n_upd := n_upd + 1;
    else
      insert into nazaha.accounts(institution_id, role, full_name, email, university_number, faculty)
      values (c.institution_id, v_role, v_name, v_email, v_num, case when v_role = 'dean' then v_fac end);
      n_new := n_new + 1;
    end if;
  end loop;
  insert into nazaha.events(actor_id, type, detail, source)
  values (c.account_id, 'staff_imported',
          jsonb_build_object('new', n_new, 'updated', n_upd, 'skipped', jsonb_array_length(v_skipped)), 'admin');
  return jsonb_build_object('new', n_new, 'updated', n_upd, 'skipped', v_skipped);
end $$;

-- Typing a student's email in the staff form no longer turns him into staff on its own: the server names
-- the student and the panel asks, then repeats the call with p_convert_student.
drop function public.nz_admin_upsert_staff(text, uuid, text, text, text, text, boolean, text, text);
create function public.nz_admin_upsert_staff(p_token text, p_id uuid, p_full_name text, p_email text, p_number text,
  p_role text default 'proctor', p_active boolean default true, p_password text default null, p_faculty text default null,
  p_convert_student boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_id uuid; v_other nazaha.accounts; v_was_student boolean := false;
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
    select * into v_other from nazaha.accounts
    where institution_id = c.institution_id and lower(email) = lower(trim(p_email));
    if found then
      if (v_other.role <> 'student' and v_other.deleted_at is null)
         or exists (select 1 from nazaha.session_students where account_id = v_other.id) then
        raise exception 'NZ_EMAIL_TAKEN' using errcode = '23505';
      end if;
      if v_other.role = 'student' and not coalesce(p_convert_student, false) then
        raise exception 'NZ_EMAIL_IS_STUDENT' using errcode = '23505',
          detail = concat_ws(' · ', v_other.full_name, v_other.university_number);
      end if;
      v_was_student := v_other.role = 'student';
      p_id := v_other.id;
      update nazaha.accounts set role = p_role, deleted_at = null where id = p_id;
      update nazaha.auth_sessions set revoked_at = now() where account_id = p_id and revoked_at is null;
    end if;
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
  values (v_id, c.account_id, 'staff_saved',
          jsonb_build_object('role', p_role, 'active', p_active) ||
            case when v_was_student then '{"was_student": true}'::jsonb else '{}'::jsonb end, 'admin');
  return jsonb_build_object('id', v_id);
end $$;

-- Small edits to two functions, written as edits so changes made by other migrations to the same functions survive.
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
  -- The student import says which numbers it did not write (the number belongs to a staff account).
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$v_num text; v_email text; v_other nazaha.accounts;$a$,
    $b$v_num text; v_email text; v_other nazaha.accounts; v_skipped jsonb := '[]'::jsonb;$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$elsif v_ins is not null then n_upd := n_upd + 1; end if;$a$,
    $b$elsif v_ins is not null then n_upd := n_upd + 1; else v_skipped := v_skipped || to_jsonb(v_num); end if;$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$'email_taken', v_taken);$a$,
    $b$'email_taken', v_taken, 'skipped', v_skipped);$b$);
  -- The profile names each device, so the admin can sign one out from there.
  perform pg_temp.nz_edit('public.nz_admin_student_profile(text,uuid)',
    $a$jsonb_agg(jsonb_build_object('platform', d.platform, 'model', d.model,$a$,
    $b$jsonb_agg(jsonb_build_object('id', d.id, 'platform', d.platform, 'model', d.model,$b$);
end $m$;

revoke all on function public.nz_admin_institution(text) from public;
revoke all on function public.nz_admin_find_students(text, text, text, text, int, int) from public;
revoke all on function public.nz_admin_find_sessions(text, date, date, text, boolean, int, int) from public;
revoke all on function public.nz_admin_find_exams(text, date, date, text, int, int) from public;
revoke all on function public.nz_admin_exam_conflicts(text, uuid, text, timestamptz, int) from public;
revoke all on function public.nz_admin_actions(text, date, date, int, int) from public;
revoke all on function public.nz_admin_import_staff(text, jsonb) from public;
revoke all on function public.nz_admin_upsert_staff(text, uuid, text, text, text, text, boolean, text, text, boolean) from public;
grant execute on function public.nz_admin_institution(text) to anon, authenticated;
grant execute on function public.nz_admin_find_students(text, text, text, text, int, int) to anon, authenticated;
grant execute on function public.nz_admin_find_sessions(text, date, date, text, boolean, int, int) to anon, authenticated;
grant execute on function public.nz_admin_find_exams(text, date, date, text, int, int) to anon, authenticated;
grant execute on function public.nz_admin_exam_conflicts(text, uuid, text, timestamptz, int) to anon, authenticated;
grant execute on function public.nz_admin_actions(text, date, date, int, int) to anon, authenticated;
grant execute on function public.nz_admin_import_staff(text, jsonb) to anon, authenticated;
grant execute on function public.nz_admin_upsert_staff(text, uuid, text, text, text, text, boolean, text, text, boolean) to anon, authenticated;
