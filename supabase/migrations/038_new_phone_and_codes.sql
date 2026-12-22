-- Two protections against signing in as somebody else. Neither adds a step in the exam hall.
--  1. The proctor is told when a student signed in on another phone shortly before the exam.
--  2. Activation codes are random, single-use and expire; the server makes them, not the university.
-- The no-phone form can show the student's name before anything is recorded.
--
-- Rollback: re-run nz_mark_no_device, do_checkin, nz_session_state, nz_admin_session_detail (015-035),
-- nz_activate (007), nz_admin_import_students and nz_admin_set_student (004), nz_app_config (032),
-- then drop the two columns and the functions that are new here.

alter table nazaha.session_students add column new_phone boolean not null default false;
alter table nazaha.accounts add column verify_code_expires_at timestamptz;

-- ---------------------------------------------------------------- check-in

-- Signed in less than three days ago after having used another sign-in before.
-- A first sign-in is not flagged, or every new student would be.
create or replace function nazaha.is_new_phone(p_device uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from nazaha.devices d
    where d.id = p_device and d.created_at > now() - interval '72 hours'
      and exists (select 1 from nazaha.devices o where o.account_id = d.account_id and o.created_at < d.created_at));
$$;
revoke all on function nazaha.is_new_phone(uuid) from public, anon, authenticated;

create or replace function nazaha.do_checkin(c nazaha.ctx, s nazaha.sessions, p_device uuid, p_seat text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a nazaha.accounts; ss nazaha.session_students; v_ble int; v_med text; v_other text;
begin
  perform nazaha.expire_sessions();
  select acc.* into a from nazaha.accounts acc join nazaha.devices d on d.account_id = acc.id
  where d.id = p_device and d.revoked_at is null;
  if not found or a.institution_id <> s.institution_id or a.role <> 'student' or not a.active then
    raise exception 'NZ_BAD_QR' using errcode = '22023';
  end if;
  select coalesce(y.course_name, y.hall_name, 'جلسة أخرى') into v_other
  from nazaha.session_students x join nazaha.sessions y on y.id = x.session_id
  where x.account_id = a.id and y.id <> s.id and y.status <> 'ended' limit 1;
  if v_other is not null then raise exception 'NZ_IN_OTHER_SESSION' using errcode = '55000', detail = v_other; end if;
  select coalesce(max(ble_id), 0) + 1 into v_ble from nazaha.session_students where session_id = s.id;
  insert into nazaha.session_students(session_id, account_id, device_id, seat, ble_id, checked_in_by, new_phone)
  values (s.id, a.id, p_device, nullif(trim(p_seat),''), v_ble, c.account_id, nazaha.is_new_phone(p_device))
  on conflict (session_id, account_id) do update
    set device_id = excluded.device_id, seat = coalesce(excluded.seat, nazaha.session_students.seat),
        checked_in_by = excluded.checked_in_by, relock_requested = true, alert = null,
        new_phone = excluded.new_phone,
        state = case when nazaha.session_students.state in ('no_device','powered_off') then 'checked_in' else nazaha.session_students.state end
  returning * into ss;
  select note into v_med from nazaha.medical_exceptions where account_id = a.id and (valid_until is null or valid_until >= current_date);
  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, a.id, c.account_id, 'checked_in', jsonb_build_object('seat', ss.seat, 'new_phone', ss.new_phone), 'proctor');
  return jsonb_build_object('account_id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
    'faculty', a.faculty, 'seat', ss.seat, 'medical_note', v_med,
    'new_phone', ss.new_phone,
    'checked_count', (select count(*) from nazaha.session_students where session_id = s.id));
end $$;
revoke all on function nazaha.do_checkin(nazaha.ctx, nazaha.sessions, uuid, text) from public, anon, authenticated;

-- Name behind a student number, shown before "no phone" is recorded.
create or replace function public.nz_find_student(p_token text, p_session_id uuid, p_number text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; a nazaha.accounts;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  select * into a from nazaha.accounts
  where institution_id = s.institution_id and university_number = trim(p_number)
    and role = 'student' and active and deleted_at is null;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  return jsonb_build_object('full_name', a.full_name, 'university_number', a.university_number, 'faculty', a.faculty);
end $$;
revoke all on function public.nz_find_student(text, uuid, text) from public, anon, authenticated;
grant execute on function public.nz_find_student(text, uuid, text) to anon, authenticated, service_role;

-- Suspended and deleted accounts can no longer be recorded as "no phone".
do $patch$
declare d text; n text;
begin
  d := pg_get_functiondef('public.nz_mark_no_device(text,uuid,text,text,text)'::regprocedure);
  n := regexp_replace(d, 'and role = ''student'';', 'and role = ''student'' and active and deleted_at is null;');
  if n = d then raise exception 'patch did not apply to nz_mark_no_device'; end if;
  execute n;
end $patch$;

-- The hall list and the university's session page show the new-phone flag.
do $patch$
declare
  r record; v_def text; v_new text;
begin
  for r in select * from (values
    ('public.nz_session_state(text,uuid)'::regprocedure,
     $a$'violation', ss.violation,$a$,
     $b$'new_phone', ss.new_phone, 'violation', ss.violation,$b$),
    ('public.nz_admin_session_detail(text,uuid)'::regprocedure,
     $a$'violation', x.violation,$a$,
     $b$'new_phone', x.new_phone, 'violation', x.violation,$b$)
  ) t(fn, old, new) loop
    v_def := pg_get_functiondef(r.fn);
    v_new := replace(v_def, r.old, r.new);
    if v_new = v_def then raise exception 'patch did not apply to %', r.fn; end if;
    execute v_new;
  end loop;
end $patch$;

-- ---------------------------------------------------------------- activation codes

-- 10 characters from 32 that cannot be confused with each other (no 0/O, 1/I): 50 random bits.
create or replace function nazaha.new_activation_code()
returns text language sql volatile set search_path = '' as $$
  select string_agg(substr('23456789ABCDEFGHJKLMNPQRSTUVWXYZ', (get_byte(b, i) & 31) + 1, 1), '' order by i)
  from (select extensions.gen_random_bytes(10) b) x, generate_series(0, 9) i;
$$;
revoke all on function nazaha.new_activation_code() from public, anon, authenticated;

-- Codes are returned once, for printing, and stored only as a hash.
--   p_account_id null: up to 500 students who have neither a password nor a live code; call until empty.
--   p_account_id set:  a fresh code for one student, which also ends the old password and sign-in.
create or replace function public.nz_admin_issue_codes(p_token text, p_account_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; r record; v_code text; v_out jsonb := '[]'::jsonb; v_until timestamptz := now() + interval '14 days';
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  if (select login_method from nazaha.institutions where id = c.institution_id) <> 'password' then
    raise exception 'NZ_USE_UNIVERSITY_LOGIN' using errcode = '55000';
  end if;
  if p_account_id is not null and exists (
      select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
      where ss.account_id = p_account_id and ss.state not in ('finished','no_device') and s.status <> 'ended') then
    raise exception 'NZ_IN_EXAM' using errcode = '55000';
  end if;
  for r in
    select id, university_number, full_name, faculty from nazaha.accounts
    where institution_id = c.institution_id and role = 'student' and active and deleted_at is null
      and (id = p_account_id
           or (p_account_id is null and password_hash is null
               and (verify_code_hash is null or verify_code_expires_at is null or verify_code_expires_at <= now())))
    order by university_number limit 500 for update
  loop
    v_code := nazaha.new_activation_code();
    -- A low bcrypt cost is enough: the code is random, not chosen by a person.
    update nazaha.accounts set verify_code_hash = extensions.crypt(v_code, extensions.gen_salt('bf', 4)),
      verify_code_expires_at = v_until, password_hash = null, updated_at = now()
    where id = r.id;
    v_out := v_out || jsonb_build_object('number', r.university_number, 'name', r.full_name, 'faculty', r.faculty,
      'code', substr(v_code, 1, 5) || '-' || substr(v_code, 6));
  end loop;
  if p_account_id is not null then
    if jsonb_array_length(v_out) = 0 then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
    update nazaha.auth_sessions set revoked_at = now() where account_id = p_account_id and revoked_at is null;
    update nazaha.devices set revoked_at = now(), revoked_reason = 'code_reissued' where account_id = p_account_id and revoked_at is null;
  end if;
  if jsonb_array_length(v_out) > 0 then
    insert into nazaha.events(account_id, actor_id, type, detail, source)
    values (p_account_id, c.account_id, 'codes_issued', jsonb_build_object('count', jsonb_array_length(v_out)), 'admin');
  end if;
  return jsonb_build_object('codes', v_out, 'expires_at', v_until);
end $$;
revoke all on function public.nz_admin_issue_codes(text, uuid) from public, anon, authenticated;
grant execute on function public.nz_admin_issue_codes(text, uuid) to anon, authenticated, service_role;

create or replace function public.nz_activate(
  p_institution text, p_number text, p_verify_code text, p_new_password text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  i nazaha.institutions;
  a nazaha.accounts;
  v_code text := upper(regexp_replace(coalesce(p_verify_code, ''), '[^0-9A-Za-z]', '', 'g'));
  v_key text := 'act:' || lower(coalesce(p_institution,'')) || ':' || trim(coalesce(p_number,''));
begin
  perform nazaha.rate_check(v_key);
  if length(coalesce(p_new_password,'')) < 8 then
    raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023';
  end if;
  select * into i from nazaha.institutions where code = lower(p_institution);
  if i.login_method = 'microsoft' then
    raise exception 'NZ_USE_UNIVERSITY_LOGIN' using errcode = '55000';
  end if;
  select * into a from nazaha.accounts
  where institution_id = i.id and university_number = trim(p_number)
    and role = 'student' and active and deleted_at is null
  for update;
  -- One answer for a wrong number, a wrong code, a used code and an expired one.
  if not found or a.password_hash is not null or a.verify_code_hash is null
     or a.verify_code_expires_at is null or a.verify_code_expires_at <= now()
     or a.verify_code_hash <> extensions.crypt(v_code, a.verify_code_hash) then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_ACTIVATION');
  end if;
  update nazaha.accounts
    set password_hash = extensions.crypt(p_new_password, extensions.gen_salt('bf', 10)),
        verify_code_hash = null, verify_code_expires_at = null, updated_at = now()
    where id = a.id;
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);
end $$;

-- Codes in the file are ignored: universities tend to use national numbers, which classmates may know.
create or replace function public.nz_admin_import_students(p_token text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; r jsonb; n_new int := 0; n_upd int := 0; v_ins boolean;
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    continue when coalesce(trim(r->>'number'),'') = '' or coalesce(trim(r->>'name'),'') = '';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email)
    values (c.institution_id, 'student', trim(r->>'number'), trim(r->>'name'), nullif(trim(r->>'faculty'),''),
            nullif(lower(trim(r->>'email')),''))
    on conflict (institution_id, university_number) do update set
      full_name = excluded.full_name,
      faculty = coalesce(excluded.faculty, nazaha.accounts.faculty),
      email = coalesce(excluded.email, nazaha.accounts.email),
      -- A student who deleted the account and is still on the university's list can start again.
      active = nazaha.accounts.active or nazaha.accounts.deleted_at is not null,
      deleted_at = null,
      updated_at = now()
    where nazaha.accounts.role = 'student'
    returning (xmax = 0) into v_ins;
    if v_ins then n_new := n_new + 1; elsif v_ins is not null then n_upd := n_upd + 1; end if;
  end loop;
  insert into nazaha.events(actor_id, type, detail, source)
  values (c.account_id, 'students_imported', jsonb_build_object('new', n_new, 'updated', n_upd), 'admin');
  return jsonb_build_object('new', n_new, 'updated', n_upd);
end $$;

create or replace function public.nz_admin_set_student(
  p_token text, p_account_id uuid, p_active boolean default null, p_reset_password boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  update nazaha.accounts set
    active = coalesce(p_active, active),
    password_hash = case when p_reset_password then null else password_hash end,
    verify_code_hash = case when p_reset_password then null else verify_code_hash end,
    updated_at = now()
  where id = p_account_id and institution_id = c.institution_id and role = 'student';
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if p_reset_password or p_active = false then
    update nazaha.auth_sessions set revoked_at = now() where account_id = p_account_id and revoked_at is null;
  end if;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (p_account_id, c.account_id, 'student_changed',
          jsonb_build_object('active', p_active, 'reset', coalesce(p_reset_password, false)), 'admin');
end $$;

-- Universities a student without a university address can pick when signing in by number.
create or replace function public.nz_app_config()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'microsoft', coalesce((select value from nazaha.app_config where key = 'microsoft'), jsonb_build_object('enabled', false)),
    'demo_button', coalesce((select (value->>'enabled')::boolean from nazaha.app_config where key = 'demo_button'), false),
    'universities', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name) order by name)
                              from nazaha.institutions where code <> 'demo'), '[]'::jsonb))
$$;
