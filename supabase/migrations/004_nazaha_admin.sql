-- =====================================================================
-- نزاهة — 004: لوحة الجامعة (المدير فقط)
-- =====================================================================

create or replace function public.nz_admin_overview(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  perform nazaha.expire_sessions();
  return jsonb_build_object(
    'server_now', now(),
    'running', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
        'ends_at', s.ends_at,
        'proctor', (select full_name from nazaha.accounts where id = s.opened_by),
        'students', (select count(*) from nazaha.session_students where session_id = s.id),
        'red', (select count(*) from nazaha.session_students ss
                where ss.session_id = s.id and nazaha.status_rank(nazaha.student_status(ss, s)) = 0)
      ) order by s.created_at desc)
      from nazaha.sessions s where s.institution_id = c.institution_id and s.status <> 'ended'), '[]'::jsonb),
    'today', jsonb_build_object(
      'sessions', (select count(*) from nazaha.sessions where institution_id = c.institution_id
                   and created_at::date = current_date),
      'violations', (select count(*) from nazaha.events e join nazaha.sessions s on s.id = e.session_id
                     where s.institution_id = c.institution_id and e.type = 'decision_violation'
                       and e.at::date = current_date)));
end $$;

create or replace function public.nz_admin_list(
  p_token text, p_kind text, p_query text default null, p_limit int default 300)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_q text := nullif(trim(p_query), ''); v_lim int := least(greatest(coalesce(p_limit,300),1),1000);
begin
  c := nazaha.auth(p_token, array['admin']);

  if p_kind = 'proctors' then
    return coalesce((select jsonb_agg(j order by j->>'full_name') from (
      select jsonb_build_object('id', a.id, 'full_name', a.full_name, 'email', a.email,
        'university_number', a.university_number, 'faculty', a.faculty, 'role', a.role, 'active', a.active,
        'has_password', a.password_hash is not null) j
      from nazaha.accounts a where a.institution_id = c.institution_id and a.role in ('proctor','admin')
        and a.deleted_at is null) t), '[]'::jsonb);

  elsif p_kind = 'students' then
    return coalesce((select jsonb_agg(j) from (
      select jsonb_build_object('id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
        'faculty', a.faculty, 'email', a.email, 'active', a.active, 'activated', a.password_hash is not null,
        'medical_note', m.note, 'medical_until', m.valid_until) j
      from nazaha.accounts a left join nazaha.medical_exceptions m on m.account_id = a.id
      where a.institution_id = c.institution_id and a.role = 'student' and a.deleted_at is null
        and (v_q is null or a.university_number ilike v_q || '%' or a.full_name ilike '%' || v_q || '%')
      order by a.university_number limit v_lim) t), '[]'::jsonb);

  elsif p_kind = 'devices' then
    return coalesce((select jsonb_agg(j) from (
      select jsonb_build_object('id', d.id, 'account_id', a.id, 'full_name', a.full_name, 'role', a.role,
        'platform', d.platform, 'model', d.model, 'app_version', d.app_version,
        'created_at', d.created_at, 'last_seen_at', d.last_seen_at) j
      from nazaha.devices d join nazaha.accounts a on a.id = d.account_id
      where a.institution_id = c.institution_id and d.revoked_at is null
        and (case when v_q = 'students' then a.role = 'student' else a.role in ('proctor','admin') end)
      order by d.last_seen_at desc nulls last limit v_lim) t), '[]'::jsonb);

  elsif p_kind = 'exams' then
    return coalesce((select jsonb_agg(j) from (
      select jsonb_build_object('id', e.id, 'course_name', e.course_name, 'course_code', e.course_code,
        'hall_name', h.name, 'starts_at', e.starts_at, 'duration_min', e.duration_min,
        'proctor_id', e.proctor_id, 'proctor_name', p.full_name) j
      from nazaha.exams e left join nazaha.halls h on h.id = e.hall_id
      left join nazaha.accounts p on p.id = e.proctor_id
      where e.institution_id = c.institution_id and e.starts_at > now() - interval '30 days'
      order by e.starts_at nulls last limit v_lim) t), '[]'::jsonb);

  elsif p_kind = 'halls' then
    return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'building', building) order by name)
      from nazaha.halls where institution_id = c.institution_id), '[]'::jsonb);

  elsif p_kind = 'log' then
    return coalesce((select jsonb_agg(j) from (
      select jsonb_build_object('id', e.id, 'at', e.at, 'type', e.type, 'detail', e.detail, 'battery', e.battery,
        'course_name', s.course_name, 'hall_name', s.hall_name,
        'student', st.full_name, 'student_number', st.university_number,
        'actor', ac.full_name, 'session_id', s.id) j
      from nazaha.events e
      join nazaha.sessions s on s.id = e.session_id
      left join nazaha.accounts st on st.id = e.account_id and st.role = 'student'
      left join nazaha.accounts ac on ac.id = e.actor_id
      where s.institution_id = c.institution_id
        and (e.type like 'decision_%' or e.type in ('exit_attempt','boot_unlocked','lock_failed','shutdown',
             'sweep_detected','no_device','session_started','session_ended','power_request'))
        and (v_q is null or v_q <> 'violations' or e.type = 'decision_violation')
      order by e.at desc limit v_lim) t), '[]'::jsonb);

  elsif p_kind = 'sessions' then
    return coalesce((select jsonb_agg(j) from (
      select jsonb_build_object('id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name,
        'status', s.status, 'started_at', s.started_at, 'ended_at', s.ended_at, 'created_at', s.created_at,
        'proctor', p.full_name,
        'students', (select count(*) from nazaha.session_students where session_id = s.id),
        'violations', (select count(*) from nazaha.session_students where session_id = s.id and violation)) j
      from nazaha.sessions s left join nazaha.accounts p on p.id = s.opened_by
      where s.institution_id = c.institution_id
      order by s.created_at desc limit v_lim) t), '[]'::jsonb);
  end if;
  raise exception 'NZ_BAD_INPUT' using errcode = '22023';
end $$;

create or replace function public.nz_admin_upsert_staff(
  p_token text, p_id uuid, p_full_name text, p_email text, p_number text,
  p_role text default 'proctor', p_active boolean default true, p_password text default null,
  p_faculty text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_id uuid;
begin
  c := nazaha.auth(p_token, array['admin']);
  if p_role not in ('proctor','admin') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if p_password is not null and length(p_password) < 8 then
    raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023';
  end if;
  if p_id = c.account_id and (not p_active or p_role <> 'admin') then
    raise exception 'NZ_SELF_LOCKOUT' using errcode = '55000';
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
    where id = p_id and institution_id = c.institution_id and role in ('proctor','admin')
    returning id into v_id;
    if v_id is null then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
    if not coalesce(p_active, true) then
      update nazaha.auth_sessions set revoked_at = now() where account_id = v_id and revoked_at is null;
    end if;
  end if;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (v_id, c.account_id, 'staff_saved', jsonb_build_object('role', p_role, 'active', p_active), 'admin');
  return jsonb_build_object('id', v_id);
end $$;

-- استيراد قائمة الطلاب: [{"number","name","faculty","email","verify_code"}]
create or replace function public.nz_admin_import_students(p_token text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; r jsonb; n_new int := 0; n_upd int := 0; v_ins boolean;
begin
  c := nazaha.auth(p_token, array['admin']);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    continue when coalesce(trim(r->>'number'),'') = '' or coalesce(trim(r->>'name'),'') = '';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email, verify_code_hash)
    values (c.institution_id, 'student', trim(r->>'number'), trim(r->>'name'), nullif(trim(r->>'faculty'),''),
            nullif(lower(trim(r->>'email')),''),
            case when coalesce(trim(r->>'verify_code'),'') = '' then null
                 else extensions.crypt(trim(r->>'verify_code'), extensions.gen_salt('bf', 8)) end)
    on conflict (institution_id, university_number) do update set
      full_name = excluded.full_name,
      faculty = coalesce(excluded.faculty, nazaha.accounts.faculty),
      email = coalesce(excluded.email, nazaha.accounts.email),
      verify_code_hash = coalesce(excluded.verify_code_hash, nazaha.accounts.verify_code_hash),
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
  c := nazaha.auth(p_token, array['admin']);
  update nazaha.accounts set
    active = coalesce(p_active, active),
    password_hash = case when p_reset_password then null else password_hash end,
    updated_at = now()
  where id = p_account_id and institution_id = c.institution_id and role = 'student';
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if p_reset_password or p_active = false then
    update nazaha.auth_sessions set revoked_at = now() where account_id = p_account_id and revoked_at is null;
  end if;
end $$;

create or replace function public.nz_admin_revoke_device(p_token text, p_device_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  update nazaha.devices d set revoked_at = now(), revoked_reason = 'admin'
  from nazaha.accounts a
  where d.id = p_device_id and a.id = d.account_id and a.institution_id = c.institution_id and d.revoked_at is null;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  update nazaha.auth_sessions set revoked_at = now() where device_id = p_device_id and revoked_at is null;
  insert into nazaha.events(actor_id, type, detail, source)
  values (c.account_id, 'device_revoked', jsonb_build_object('device_id', p_device_id), 'admin');
end $$;

create or replace function public.nz_admin_upsert_exam(
  p_token text, p_id uuid, p_course_name text, p_course_code text, p_hall_name text,
  p_starts_at timestamptz, p_duration_min int, p_proctor_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_hall uuid; v_id uuid;
begin
  c := nazaha.auth(p_token, array['admin']);
  if coalesce(p_duration_min, 60) not between 5 and 480 then raise exception 'NZ_BAD_DURATION' using errcode = '22023'; end if;
  if p_proctor_id is not null and not exists (
    select 1 from nazaha.accounts where id = p_proctor_id and institution_id = c.institution_id
      and role in ('proctor','admin')) then
    raise exception 'NZ_NOT_FOUND' using errcode = 'P0002';
  end if;
  if nullif(trim(p_hall_name),'') is not null then
    insert into nazaha.halls(institution_id, name) values (c.institution_id, trim(p_hall_name))
    on conflict (institution_id, name) do update set name = excluded.name
    returning id into v_hall;
  end if;
  if p_id is null then
    insert into nazaha.exams(institution_id, course_name, course_code, hall_id, starts_at, duration_min, proctor_id, created_by)
    values (c.institution_id, nullif(trim(p_course_name),''), nullif(trim(p_course_code),''), v_hall,
            p_starts_at, coalesce(p_duration_min, 60), p_proctor_id, c.account_id)
    returning id into v_id;
  else
    update nazaha.exams set course_name = nullif(trim(p_course_name),''), course_code = nullif(trim(p_course_code),''),
      hall_id = v_hall, starts_at = p_starts_at, duration_min = coalesce(p_duration_min, 60), proctor_id = p_proctor_id
    where id = p_id and institution_id = c.institution_id returning id into v_id;
    if v_id is null then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function public.nz_admin_delete_exam(p_token text, p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  delete from nazaha.exams where id = p_id and institution_id = c.institution_id;
end $$;

create or replace function public.nz_admin_set_medical(
  p_token text, p_account_id uuid, p_note text, p_valid_until date default null)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  if not exists (select 1 from nazaha.accounts where id = p_account_id and institution_id = c.institution_id) then
    raise exception 'NZ_NOT_FOUND' using errcode = 'P0002';
  end if;
  if nullif(trim(p_note),'') is null then
    delete from nazaha.medical_exceptions where account_id = p_account_id;
  else
    insert into nazaha.medical_exceptions(account_id, note, valid_until, created_by)
    values (p_account_id, trim(p_note), p_valid_until, c.account_id)
    on conflict (account_id) do update set note = excluded.note, valid_until = excluded.valid_until,
      created_by = excluded.created_by, created_at = now();
  end if;
end $$;

create or replace function public.nz_admin_session_detail(p_token text, p_session_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v jsonb;
begin
  c := nazaha.auth(p_token, array['admin']);
  v := public.nz_session_state(p_token, p_session_id);
  return v || jsonb_build_object('events', coalesce((
    select jsonb_agg(jsonb_build_object('at', e.at, 'type', e.type, 'detail', e.detail, 'battery', e.battery,
      'student', st.full_name, 'actor', ac.full_name) order by e.at desc)
    from nazaha.events e
    left join nazaha.accounts st on st.id = e.account_id
    left join nazaha.accounts ac on ac.id = e.actor_id
    where e.session_id = p_session_id), '[]'::jsonb));
end $$;

-- ======================= الصلاحيات =======================
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig, p.proname
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'nz\_%'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname = 'nz_login_external' then
      execute format('grant execute on function %s to service_role', f.sig);
    else
      execute format('grant execute on function %s to anon, authenticated, service_role', f.sig);
    end if;
  end loop;
end $$;
