-- 030: student appeals, and a public verification code for each exam record

-- ========== Appeals ==========
create table if not exists nazaha.appeals (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references nazaha.institutions(id) on delete cascade,
  session_id uuid not null references nazaha.sessions(id) on delete cascade,
  account_id uuid not null references nazaha.accounts(id) on delete cascade,
  text text not null check (length(text) between 10 and 1000),
  status text not null default 'pending' check (status in ('pending','accepted','rejected')),
  decision_note text check (decision_note is null or length(decision_note) <= 500),
  decided_by uuid references nazaha.accounts(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique (session_id, account_id)
);
alter table nazaha.appeals enable row level security;
create index if not exists appeals_inst_status_idx on nazaha.appeals(institution_id, status, created_at desc);
create index if not exists appeals_account_idx on nazaha.appeals(account_id);
create index if not exists appeals_decided_by_idx on nazaha.appeals(decided_by);

-- The student's finished exams, outcome and appeal status.
create or replace function public.nz_student_record(p_token text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['student']);
  perform nazaha.expire_sessions();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'session_id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name,
      'started_at', s.started_at, 'ended_at', coalesce(s.ended_at, s.ends_at), 'status', s.status,
      'violation', ss.violation, 'excused', ss.excused,
      'can_appeal', ss.violation and s.status = 'ended' and coalesce(s.ended_at, s.ends_at) > now() - interval '14 days'
                    and not exists (select 1 from nazaha.appeals a where a.session_id = s.id and a.account_id = c.account_id),
      'appeal', (select jsonb_build_object('status', a.status, 'text', a.text, 'decision_note', a.decision_note,
                   'created_at', a.created_at, 'decided_at', a.decided_at)
                 from nazaha.appeals a where a.session_id = s.id and a.account_id = c.account_id)
    ) order by s.created_at desc)
    from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
    where ss.account_id = c.account_id and s.created_at > now() - interval '1 year'), '[]'::jsonb);
end $$;

create or replace function public.nz_student_appeal(p_token text, p_session_id uuid, p_text text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; s nazaha.sessions; ss nazaha.session_students; v_text text := trim(coalesce(p_text,'')); v_id uuid;
begin
  c := nazaha.auth(p_token, array['student']);
  perform nazaha.expire_sessions();
  select * into s from nazaha.sessions where id = p_session_id and institution_id = c.institution_id;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  select * into ss from nazaha.session_students where session_id = s.id and account_id = c.account_id;
  if not found or not ss.violation then raise exception 'NZ_NO_VIOLATION' using errcode = '55000'; end if;
  if s.status <> 'ended' then raise exception 'NZ_EXAM_NOT_ENDED' using errcode = '55000'; end if;
  if coalesce(s.ended_at, s.ends_at) < now() - interval '14 days' then raise exception 'NZ_APPEAL_CLOSED' using errcode = '55000'; end if;
  if length(v_text) < 10 or length(v_text) > 1000 then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if exists (select 1 from nazaha.appeals where session_id = s.id and account_id = c.account_id) then
    raise exception 'NZ_APPEAL_EXISTS' using errcode = '23505';
  end if;
  insert into nazaha.appeals(institution_id, session_id, account_id, text) values (c.institution_id, s.id, c.account_id, v_text)
  returning id into v_id;
  insert into nazaha.events(session_id, account_id, actor_id, type, source) values (s.id, c.account_id, c.account_id, 'appeal_submitted', 'device');
  return jsonb_build_object('id', v_id);
end $$;

-- Admins see their institution; deans see their faculty.
create or replace function public.nz_admin_appeals(p_token text, p_status text default 'pending')
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_fac text;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  v_fac := nazaha.scope_faculty(c);
  return coalesce((select jsonb_agg(j order by j->>'created_at' desc) from (
    select jsonb_build_object('id', a.id, 'status', a.status, 'text', a.text, 'decision_note', a.decision_note,
      'created_at', a.created_at, 'decided_at', a.decided_at, 'decided_by', d.full_name,
      'student', st.full_name, 'student_number', st.university_number, 'faculty', st.faculty,
      'session_id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'started_at', s.started_at,
      'violation', ss.violation,
      'events', coalesce((select jsonb_agg(jsonb_build_object('at', e.at, 'type', e.type, 'actor', ac.full_name) order by e.at)
          from nazaha.events e left join nazaha.accounts ac on ac.id = e.actor_id
          where e.session_id = s.id and e.account_id = st.id
            and e.type in ('exit_attempt','screen_opened','boot_unlocked','sweep_detected','lock_failed','shutdown','decision_violation','decision_excuse','decision_clear_violation')), '[]'::jsonb)) j
    from nazaha.appeals a
    join nazaha.sessions s on s.id = a.session_id
    join nazaha.accounts st on st.id = a.account_id
    left join nazaha.session_students ss on ss.session_id = a.session_id and ss.account_id = a.account_id
    left join nazaha.accounts d on d.id = a.decided_by
    where a.institution_id = c.institution_id
      and (p_status is null or p_status = 'all' or a.status = p_status)
      and (v_fac is null or st.faculty = v_fac)
    order by a.created_at desc limit 500) q), '[]'::jsonb);
end $$;

create or replace function public.nz_admin_decide_appeal(p_token text, p_appeal uuid, p_accept boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_fac text; a nazaha.appeals; v_note text := nullif(left(trim(coalesce(p_note,'')), 500), '');
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  perform nazaha.deny_demo_write(c);
  v_fac := nazaha.scope_faculty(c);
  select * into a from nazaha.appeals where id = p_appeal and institution_id = c.institution_id for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v_fac is not null and not exists (select 1 from nazaha.accounts where id = a.account_id and faculty = v_fac) then
    raise exception 'NZ_NOT_FOUND' using errcode = 'P0002';
  end if;
  if a.status <> 'pending' then raise exception 'NZ_APPEAL_DECIDED' using errcode = '55000'; end if;
  update nazaha.appeals set status = case when p_accept then 'accepted' else 'rejected' end,
    decision_note = v_note, decided_by = c.account_id, decided_at = now() where id = a.id;
  if p_accept then
    update nazaha.session_students set violation = false, excused = true where session_id = a.session_id and account_id = a.account_id;
  end if;
  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (a.session_id, a.account_id, c.account_id, case when p_accept then 'appeal_accepted' else 'appeal_rejected' end,
          jsonb_build_object('note', v_note), 'admin');
  return jsonb_build_object('ok', true);
end $$;

-- ========== Record verification ==========
alter table nazaha.sessions add column if not exists verify_code text;
update nazaha.sessions set verify_code = upper(substr(encode(extensions.gen_random_bytes(8), 'hex'), 1, 12)) where verify_code is null;
alter table nazaha.sessions alter column verify_code set default upper(substr(encode(extensions.gen_random_bytes(8), 'hex'), 1, 12));
alter table nazaha.sessions alter column verify_code set not null;
create unique index if not exists sessions_verify_code_uq on nazaha.sessions(verify_code);

-- Public, unauthenticated: confirms a record is genuine using totals only, never student names.
create or replace function public.nz_verify_record(p_code text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare s nazaha.sessions; v_code text := upper(regexp_replace(coalesce(p_code,''), '[^0-9A-Fa-f]', '', 'g'));
begin
  if length(v_code) <> 12 then return jsonb_build_object('valid', false); end if;
  select * into s from nazaha.sessions where verify_code = v_code;
  if not found then return jsonb_build_object('valid', false); end if;
  return jsonb_build_object('valid', true,
    'institution', (select name from nazaha.institutions where id = s.institution_id),
    'course_name', s.course_name, 'hall_name', s.hall_name, 'status', s.status,
    'started_at', s.started_at, 'ended_at', coalesce(s.ended_at, s.ends_at),
    'proctor', (select full_name from nazaha.accounts where id = s.opened_by),
    'students', (select count(*) from nazaha.session_students where session_id = s.id),
    'violations', (select count(*) from nazaha.session_students where session_id = s.id and violation),
    'excused', (select count(*) from nazaha.session_students where session_id = s.id and excused),
    'appeals', (select count(*) from nazaha.appeals where session_id = s.id),
    'last_change', (select max(at) from nazaha.events where session_id = s.id));
end $$;

revoke all on function public.nz_student_record(text) from public;
revoke all on function public.nz_student_appeal(text,uuid,text) from public;
revoke all on function public.nz_admin_appeals(text,text) from public;
revoke all on function public.nz_admin_decide_appeal(text,uuid,boolean,text) from public;
revoke all on function public.nz_verify_record(text) from public;
grant execute on function public.nz_student_record(text) to anon, authenticated;
grant execute on function public.nz_student_appeal(text,uuid,text) to anon, authenticated;
grant execute on function public.nz_admin_appeals(text,text) to anon, authenticated;
grant execute on function public.nz_admin_decide_appeal(text,uuid,boolean,text) to anon, authenticated;
grant execute on function public.nz_verify_record(text) to anon, authenticated;

-- Expose the code on the printed record.
do $$
declare d text := pg_get_functiondef('public.nz_admin_session_detail(text,uuid)'::regprocedure);
  f text := $a$'meta', jsonb_build_object('created_at', s.created_at,$a$;
begin
  if position(f in d) = 0 then raise exception 'PATCH_MISS detail meta'; end if;
  execute replace(d, f, $b$'meta', jsonb_build_object('verify_code', s.verify_code, 'created_at', s.created_at,$b$);
end $$;
