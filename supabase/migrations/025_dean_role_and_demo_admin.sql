-- 025: دور «مسؤول كلية» (عميد أو رئيس قسم) بيشوف كليته بس، ودخول تجريبي للوحة الجامعة بضغطة (قراءة فقط)

-- 1) الدور الجديد
alter table nazaha.accounts drop constraint accounts_role_check;
alter table nazaha.accounts add constraint accounts_role_check check (role in ('student','proctor','admin','dean'));

-- 2) تعديلات نصية دقيقة على دوال موجودة (بتفشل إذا النص مش موجود، عشان ما يصير تعديل غلط بصمت)
create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path to '' as $$
declare d text;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_from in d) = 0 then raise exception 'PATCH_MISS % : %', p_fn, p_from; end if;
  execute replace(d, p_from, p_to);
end $$;

-- التحقق بخطوتين إلزامي لمسؤول الكلية مثل المدير
select nazaha._patch('nazaha.auth(text,text[])'::regprocedure,
  $a$r.role = 'admin' and not nazaha.admin_has_2fa$a$, $b$r.role in ('admin','dean') and not nazaha.admin_has_2fa$b$);
select nazaha._patch('public.nz_admin_2fa_status(text)'::regprocedure, $a$if c.role <> 'admin' then$a$, $b$if c.role not in ('admin','dean') then$b$);
select nazaha._patch('public.nz_admin_2fa_setup(text)'::regprocedure, $a$if c.role <> 'admin' then$a$, $b$if c.role not in ('admin','dean') then$b$);
select nazaha._patch('public.nz_admin_2fa_enable(text,text)'::regprocedure, $a$if c.role <> 'admin' then$a$, $b$if c.role not in ('admin','dean') then$b$);

select nazaha._patch('public.nz_login(text,text,text,jsonb,text)'::regprocedure,
  $a$if a.role = 'admin' and nazaha.admin_has_2fa(a.id) then$a$, $b$if a.role in ('admin','dean') and nazaha.admin_has_2fa(a.id) then$b$);

-- المدير بيقدر يضيف مسؤول كلية (لازم كلية)
select nazaha._patch('public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)'::regprocedure,
  $a$if p_role not in ('proctor','admin') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;$a$,
  $b$if p_role not in ('proctor','admin','dean') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if p_role = 'dean' and nullif(trim(coalesce(p_faculty, (select faculty from nazaha.accounts where id = p_id))),'') is null then
    raise exception 'NZ_FACULTY_REQUIRED' using errcode = '22023';
  end if;$b$);
select nazaha._patch('public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)'::regprocedure,
  $a$institution_id = c.institution_id and role in ('proctor','admin')$a$, $b$institution_id = c.institution_id and role in ('proctor','admin','dean')$b$);
select nazaha._patch('public.nz_admin_list(text,text,text,integer)'::regprocedure,
  $a$a.institution_id = c.institution_id and a.role in ('proctor','admin')
        and a.deleted_at is null$a$, $b$a.institution_id = c.institution_id and a.role in ('proctor','admin','dean')
        and a.deleted_at is null$b$);

-- 3) الحساب التجريبي للوحة: قراءة فقط
create or replace function nazaha.deny_demo_write(c nazaha.ctx) returns void
language plpgsql stable security definer set search_path to '' as $$
begin
  if exists (select 1 from nazaha.accounts where id = c.account_id and is_demo and role in ('admin','dean')) then
    raise exception 'NZ_DEMO_READONLY' using errcode = '42501';
  end if;
end $$;
do $$
declare f text;
begin
  foreach f in array array[
    'public.nz_admin_delete_exam(text,uuid)', 'public.nz_admin_import_students(text,jsonb)',
    'public.nz_admin_revoke_device(text,uuid)', 'public.nz_admin_set_medical(text,uuid,text,date)',
    'public.nz_admin_set_student(text,uuid,boolean,boolean)', 'public.nz_admin_upsert_exam(text,uuid,text,text,text,timestamp with time zone,integer,uuid)',
    'public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)', 'public.nz_admin_2fa_reset(text,uuid)']
  loop
    perform nazaha._patch(f::regprocedure, $a$c := nazaha.auth(p_token, array['admin']);$a$,
      $b$c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);$b$);
  end loop;
end $$;

create or replace function public.nz_demo_admin_login(p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_inst uuid; v_acc uuid;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null then return jsonb_build_object('error', 'NZ_BAD_LOGIN'); end if;
  if (select count(*) from nazaha.accounts where is_demo and faculty is distinct from 'بوت' and created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'NZ_RATE');
  end if;
  insert into nazaha.accounts(institution_id, role, full_name, faculty, is_demo)
  values (v_inst, 'admin', 'مدير تجريبي ' || nazaha.random_digits(4), 'تجربة', true) returning id into v_acc;
  insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (v_acc, extensions.gen_random_bytes(20), true, 0);
  return nazaha.issue_login(v_acc, coalesce(p_device, '{}'::jsonb));
end $$;
revoke all on function public.nz_demo_admin_login(jsonb) from public, anon, authenticated;
grant execute on function public.nz_demo_admin_login(jsonb) to anon, authenticated;

-- 4) التقارير والمحاضر: المدير بيشوف الجامعة كلها، ومسؤول الكلية بيشوف طلاب كليته بس
create or replace function nazaha.scope_faculty(c nazaha.ctx) returns text
language sql stable security definer set search_path to '' as $$
  select case when c.role = 'dean' then (select coalesce(faculty,'') from nazaha.accounts where id = c.account_id) end
$$;

create or replace function public.nz_admin_session_detail(p_token text, p_session_id uuid)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v jsonb; s nazaha.sessions; v_fac text;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  select * into s from nazaha.sessions where id = p_session_id and institution_id = c.institution_id;
  if not found then raise exception 'NZ_NOT_FOUND'; end if;
  if v_fac is null then
    v := public.nz_session_state(p_token, p_session_id);
  else
    if not exists (select 1 from nazaha.session_students x join nazaha.accounts a on a.id = x.account_id
                   where x.session_id = s.id and a.faculty = v_fac) then raise exception 'NZ_NOT_FOUND'; end if;
    v := jsonb_build_object('server_now', now(),
      'session', jsonb_build_object('id', s.id, 'status', s.status, 'course_name', s.course_name, 'hall_name', s.hall_name,
        'duration_min', s.duration_min, 'started_at', s.started_at, 'ends_at', s.ends_at),
      'students', coalesce((select jsonb_agg(j order by nazaha.status_rank(j->>'status'), j->>'seat' nulls last, j->>'full_name') from (
        select jsonb_build_object('account_id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
          'seat', x.seat, 'status', nazaha.student_status(x, s), 'battery', x.last_battery,
          'violation', x.violation, 'excused', x.excused) j
        from nazaha.session_students x join nazaha.accounts a on a.id = x.account_id
        where x.session_id = s.id and a.faculty = v_fac) q), '[]'::jsonb));
  end if;
  return v || jsonb_build_object(
    'scope', coalesce(v_fac, ''),
    'institution', (select name from nazaha.institutions where id = s.institution_id),
    'meta', jsonb_build_object('created_at', s.created_at, 'ended_at', s.ended_at, 'started_at', s.started_at,
       'course_code', (select course_code from nazaha.exams where id = s.exam_id)),
    'proctors', coalesce((
      select jsonb_agg(jsonb_build_object('full_name', a.full_name, 'university_number', a.university_number,
               'opener', a.id = s.opened_by) order by (a.id = s.opened_by) desc, a.full_name)
      from nazaha.accounts a
      where a.id = s.opened_by or a.id in (select account_id from nazaha.session_proctors where session_id = s.id)), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object('at', e.at, 'type', e.type, 'detail', e.detail, 'battery', e.battery,
        'student', st.full_name, 'student_number', st.university_number, 'actor', ac.full_name) order by e.at, e.id)
      from nazaha.events e
      left join nazaha.accounts st on st.id = e.account_id
      left join nazaha.accounts ac on ac.id = e.actor_id
      where e.session_id = p_session_id
        and (v_fac is null or (st.role = 'student' and st.faculty = v_fac) or e.type in ('session_started','session_ended'))), '[]'::jsonb));
end $$;

create or replace function public.nz_admin_sessions(p_token text, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_fac text; v_from date := coalesce(p_from, current_date - 30); v_to date := coalesce(p_to, current_date);
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  if v_to < v_from or v_to - v_from > 366 then raise exception 'NZ_BAD_RANGE'; end if;
  perform nazaha.expire_sessions();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
      'created_at', s.created_at, 'started_at', s.started_at, 'ended_at', s.ended_at,
      'proctor', (select full_name from nazaha.accounts where id = s.opened_by),
      'students', k.n, 'violations', k.v, 'excused', k.e
    ) order by s.created_at desc)
    from (select * from nazaha.sessions
          where institution_id = c.institution_id
            and (created_at at time zone 'Asia/Amman')::date between v_from and v_to
          order by created_at desc limit 500) s
    cross join lateral (
      select count(*) n, count(*) filter (where x.violation) v, count(*) filter (where x.excused) e
      from nazaha.session_students x join nazaha.accounts a on a.id = x.account_id
      where x.session_id = s.id and (v_fac is null or a.faculty = v_fac)) k
    where v_fac is null or k.n > 0), '[]'::jsonb);
end $$;

create or replace function public.nz_admin_report(p_token text, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_fac text; v_from date := coalesce(p_from, current_date - 30); v_to date := coalesce(p_to, current_date);
  v_alerts text[] := array['exit_attempt','screen_opened','boot_unlocked','sweep_detected','lock_failed','shutdown'];
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  if v_to < v_from or v_to - v_from > 366 then raise exception 'NZ_BAD_RANGE'; end if;
  return (
  with s0 as (
    select * from nazaha.sessions
    where institution_id = c.institution_id
      and (created_at at time zone 'Asia/Amman')::date between v_from and v_to),
  ss as (
    select x.*, a.faculty, s0.course_name, s0.opened_by, s0.id sid
    from nazaha.session_students x join s0 on s0.id = x.session_id join nazaha.accounts a on a.id = x.account_id
    where v_fac is null or a.faculty = v_fac),
  s as (select * from s0 where v_fac is null or id in (select sid from ss)),
  ev as (select e.* from nazaha.events e join s on s.id = e.session_id
         where v_fac is null or e.account_id in (select account_id from ss where ss.sid = e.session_id)
            or e.actor_id is not null and e.account_id is null)
  select jsonb_build_object(
    'from', v_from, 'to', v_to, 'scope', coalesce(v_fac, ''),
    'totals', jsonb_build_object(
      'sessions', (select count(*) from s),
      'students', (select count(*) from ss),
      'violations', (select count(*) from ss where violation),
      'excused', (select count(*) from ss where excused),
      'alerts', (select count(*) from ev where type = any(v_alerts)),
      'proctors', (select count(distinct opened_by) from s)),
    'by_faculty', coalesce((select jsonb_agg(r order by (r->>'violations')::int desc, r->>'name') from (
       select jsonb_build_object('name', coalesce(nullif(faculty,''),'غير محددة'), 'students', count(*),
              'violations', count(*) filter (where violation), 'excused', count(*) filter (where excused)) r
       from ss group by coalesce(nullif(faculty,''),'غير محددة')) q), '[]'::jsonb),
    'by_course', coalesce((select jsonb_agg(r order by (r->>'violations')::int desc) from (
       select jsonb_build_object('name', coalesce(nullif(course_name,''),'بدون اسم'), 'sessions', count(distinct sid),
              'students', count(*), 'violations', count(*) filter (where violation)) r
       from ss group by coalesce(nullif(course_name,''),'بدون اسم')) q), '[]'::jsonb),
    'by_proctor', coalesce((select jsonb_agg(r order by (r->>'sessions')::int desc) from (
       select jsonb_build_object('name', a.full_name, 'sessions', count(*),
              'students', (select count(*) from ss where ss.opened_by = a.id),
              'violations', (select count(*) from ss where ss.opened_by = a.id and violation),
              'decisions', (select count(*) from ev where ev.actor_id = a.id and ev.type like 'decision_%')) r
       from s join nazaha.accounts a on a.id = s.opened_by group by a.id, a.full_name) q), '[]'::jsonb),
    'by_type', coalesce((select jsonb_object_agg(type, n) from (
       select type, count(*) n from ev where type = any(v_alerts) or type like 'decision_%' group by type) q), '{}'::jsonb),
    'by_day', coalesce((select jsonb_agg(r order by r->>'day') from (
       select jsonb_build_object('day', d, 'sessions', count(distinct sid), 'students', count(*),
              'violations', count(*) filter (where violation)) r
       from (select ss.*, (s.created_at at time zone 'Asia/Amman')::date d from ss join s on s.id = ss.sid) z group by d) q), '[]'::jsonb)
  ));
end $$;

drop function nazaha._patch(regprocedure, text, text);
