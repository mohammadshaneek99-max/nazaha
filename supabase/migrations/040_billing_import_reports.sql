-- 040: correctness and scale fixes from the function-by-function review of 2026-12-22.
-- Apply after 039. Signatures are unchanged and the file can be run twice.

create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path = '' as $$
declare d text := pg_get_functiondef(p_fn);
begin
  -- Already applied.
  if position(p_to in d) > 0 and (position(p_from in d) = 0 or position(p_from in p_to) > 0) then return; end if;
  if position(p_from in d) = 0 then raise exception 'patch did not apply to % : %', p_fn, left(p_from, 80); end if;
  execute replace(d, p_from, p_to);
end $$;

-- ================================================================ billing

-- A per-student price is often in fils; two decimals turned 0.125 into 0.13.
alter table nazaha.institutions alter column bill_rate type numeric(12,3);
alter table nazaha.invoices alter column rate type numeric(12,3);

-- Days are Amman days, as in nz_owner_overview.
create or replace function nazaha.active_students(p_institution uuid, p_from date, p_to date)
returns integer language sql stable security definer set search_path = '' as $$
  select count(distinct ss.account_id)::int
  from nazaha.session_students ss
  join nazaha.sessions s on s.id = ss.session_id
  join nazaha.accounts a on a.id = ss.account_id
  where s.institution_id = p_institution and not a.is_demo
    and s.created_at >= p_from::timestamp at time zone 'Asia/Amman'
    and s.created_at < (p_to + 1)::timestamp at time zone 'Asia/Amman';
$$;

-- No second invoice for days already billed, and none for nothing. The row lock covers a double click.
select nazaha._patch('public.nz_owner_issue_invoice(text,uuid,date,date)',
  $a$  select * into i from nazaha.institutions where id = p_institution;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
$a$,
  $b$  select * into i from nazaha.institutions where id = p_institution for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if exists (select 1 from nazaha.invoices v where v.institution_id = p_institution and v.status <> 'void'
             and v.period_from <= p_to and v.period_to >= p_from) then
    raise exception 'NZ_INVOICE_EXISTS' using errcode = '23505';
  end if;
$b$);
select nazaha._patch('public.nz_owner_issue_invoice(text,uuid,date,date)',
  $a$round(v_basis * i.bill_rate, 2) end;
$a$,
  $b$round(v_basis * i.bill_rate, 2) end;
  if v_amount = 0 then raise exception 'NZ_NOTHING_TO_BILL' using errcode = '22023'; end if;
$b$);

-- ================================================================ exam sessions

-- Proctors who tap the same exam together share one session.
select nazaha._patch('public.nz_session_open(text,uuid,text,text,integer)',
  $a$where id = p_exam_id and institution_id = c.institution_id;$a$,
  $b$where id = p_exam_id and institution_id = c.institution_id for update;$b$);

select nazaha._patch('public.nz_session_start(text,uuid)',
  $a$  where id = s.id returning * into s;
$a$,
  $b$  where id = s.id and status = 'preparing' returning * into s;
  if not found then raise exception 'NZ_ALREADY_STARTED' using errcode = '55000'; end if;
$b$);

select nazaha._patch('public.nz_session_end(text,uuid)',
  $a$where id = s.id and status <> 'ended';
$a$,
  $b$where id = s.id and status <> 'ended';
  if not found then return; end if;
$b$);

select nazaha._patch('public.nz_session_extend(text,uuid,integer)',
  $a$  update nazaha.sessions set ends_at = ends_at + make_interval(mins => p_minutes),
    duration_min = duration_min + p_minutes where id = s.id returning * into s;
$a$,
  $b$  if s.duration_min + p_minutes > 480 then raise exception 'NZ_BAD_DURATION' using errcode = '22023'; end if;
  update nazaha.sessions set ends_at = ends_at + make_interval(mins => p_minutes),
    duration_min = duration_min + p_minutes where id = s.id and status = 'running' returning * into s;
  if not found then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;
$b$);

-- A session may be prepared 12 h ahead and then run for 8; the 14 h window dropped its phones mid-exam.
select nazaha._patch('public.nz_student_state(text,integer,text,boolean,boolean)',
  $a$ or y.ended_at > now() - interval '2 minutes')
    and y.created_at > now() - interval '14 hours'
$a$,
  $b$ or y.ended_at > now() - interval '2 minutes')
$b$);
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamp with time zone)',
  $a$  where x.account_id = c.account_id and y.created_at > now() - interval '14 hours'
    and (y.status <> 'ended' or y.ended_at > v_at)$a$,
  $b$  where x.account_id = c.account_id and (y.status <> 'ended' or y.ended_at > v_at)$b$);

-- A phone scanned after "no device" or a release gets the same minute of grace as a late arrival.
select nazaha._patch('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)',
  $a$        new_phone = excluded.new_phone,
$a$,
  $b$        new_phone = excluded.new_phone,
        checked_in_at = case when nazaha.session_students.state in ('no_device','finished') then now()
                             else nazaha.session_students.checked_in_at end,
$b$);

-- ================================================================ staff and students

-- Staff who deleted their account can be added again, and a taken number or email has its own error.
select nazaha._patch('public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)',
  $a$      if exists (select 1 from nazaha.accounts where id = v_id and role = 'student')
         and not exists (select 1 from nazaha.session_students where account_id = v_id) then
        p_id := v_id;
        update nazaha.accounts set role = p_role where id = v_id;
$a$,
  $b$      if exists (select 1 from nazaha.accounts where id = v_id and (role = 'student' or deleted_at is not null))
         and not exists (select 1 from nazaha.session_students where account_id = v_id) then
        p_id := v_id;
        update nazaha.accounts set role = p_role, deleted_at = null where id = v_id;
$b$);
select nazaha._patch('public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text)',
  $a$    v_id := null;
  end if;
$a$,
  $b$    v_id := null;
  end if;
  if exists (select 1 from nazaha.accounts where institution_id = c.institution_id and id is distinct from p_id
             and lower(email) = lower(trim(p_email))) then
    raise exception 'NZ_EMAIL_TAKEN' using errcode = '23505';
  end if;
  if exists (select 1 from nazaha.accounts where institution_id = c.institution_id and id is distinct from p_id
             and university_number = trim(p_number)) then
    raise exception 'NZ_NUMBER_TAKEN' using errcode = '23505';
  end if;
$b$);

-- One email clash used to abort the whole file. An account that enrolled itself without a number is
-- linked; any other clash imports the student without the email and is listed in the reply.
create or replace function public.nz_admin_import_students(p_token text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; r jsonb; n_new int := 0; n_upd int := 0; v_ins boolean; v_taken jsonb := '[]'::jsonb;
  v_num text; v_email text; v_other nazaha.accounts;
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_num := trim(r->>'number');
    v_email := nullif(lower(trim(r->>'email')), '');
    continue when coalesce(v_num,'') = '' or coalesce(trim(r->>'name'),'') = '';
    if v_email is not null then
      select * into v_other from nazaha.accounts
      where institution_id = c.institution_id and lower(email) = v_email and university_number is distinct from v_num;
      if found then
        if v_other.role = 'student' and v_other.university_number is null and not exists (
             select 1 from nazaha.accounts where institution_id = c.institution_id and university_number = v_num) then
          update nazaha.accounts set university_number = v_num where id = v_other.id;
        else
          v_taken := v_taken || to_jsonb(v_num);
          v_email := null;
        end if;
      end if;
    end if;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email)
    values (c.institution_id, 'student', v_num, trim(r->>'name'), nullif(trim(r->>'faculty'),''), v_email)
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
  return jsonb_build_object('new', n_new, 'updated', n_upd, 'email_taken', v_taken);
end $$;

select nazaha._patch('public.nz_admin_list(text,text,text,integer)',
  $a$else a.role in ('proctor','admin') end)$a$, $b$else a.role in ('proctor','admin','dean') end)$b$);

-- ================================================================ reports and polling

create index if not exists events_alert_at_idx on nazaha.events (at desc)
  where nazaha.is_alert_event(type) or type like 'decision_%';

-- The overview is polled every 10 s: one status per student instead of four, and an indexed day range.
select nazaha._patch('public.nz_admin_overview(text)',
  $a$          'red',   count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 0),
          'amber', count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 1),
          'grey',  count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 2),
          'ok',    count(*) filter (where ss.account_id is not null and nazaha.status_rank(nazaha.student_status(ss, s)) = 3),$a$,
  $b$          'red',   count(*) filter (where k.rank = 0),
          'amber', count(*) filter (where k.rank = 1),
          'grey',  count(*) filter (where k.rank = 2),
          'ok',    count(*) filter (where k.rank = 3),$b$);
select nazaha._patch('public.nz_admin_overview(text)',
  $a$        left join nazaha.session_students ss on ss.session_id = s.id
        where s.institution_id = c.institution_id and s.status <> 'ended'$a$,
  $b$        left join nazaha.session_students ss on ss.session_id = s.id
        -- offset 0 keeps the planner from evaluating the status once per filter.
        left join lateral (select nazaha.status_rank(nazaha.student_status(ss, s)) as rank offset 0) k on ss.account_id is not null
        where s.institution_id = c.institution_id and s.status <> 'ended'$b$);
select nazaha._patch('public.nz_admin_overview(text)',
  $a$          and (e.at at time zone 'Asia/Amman')::date = v_today)),$a$,
  $b$          and e.at >= v_today::timestamp at time zone 'Asia/Amman'
          and e.at < (v_today + 1)::timestamp at time zone 'Asia/Amman')),$b$);

-- A dean of one faculty lost sessions when the whole university had more than 500 in the period.
select nazaha._patch('public.nz_admin_sessions(text,date,date)',
  $a$    from (select * from nazaha.sessions
          where institution_id = c.institution_id
            and (created_at at time zone 'Asia/Amman')::date between v_from and v_to
          order by created_at desc limit 500) s$a$,
  $b$    from (select * from nazaha.sessions q
          where institution_id = c.institution_id
            and (created_at at time zone 'Asia/Amman')::date between v_from and v_to
            and (v_fac is null or exists (select 1 from nazaha.session_students x join nazaha.accounts a on a.id = x.account_id
                                          where x.session_id = q.id and a.faculty = v_fac))
          order by created_at desc limit 500) s$b$);

-- Same numbers as before; events are read once and only the types the report shows.
select nazaha._patch('public.nz_admin_report(text,date,date)',
  $a$  ev as (select e.* from nazaha.events e join s on s.id = e.session_id
         where v_fac is null or e.account_id in (select account_id from ss where ss.sid = e.session_id)
            or e.actor_id is not null and e.account_id is null)$a$,
  $b$  ev as (select e.type, e.actor_id, count(*) n
         from nazaha.events e join s on s.id = e.session_id left join ss on ss.sid = e.session_id and ss.account_id = e.account_id
         where (e.type = any(v_alerts) or e.type like 'decision_%')
           and (v_fac is null or ss.sid is not null or e.actor_id is not null and e.account_id is null)
         group by e.type, e.actor_id),
  op as (select opened_by, count(*) n, count(*) filter (where violation) v from ss group by opened_by)$b$);
select nazaha._patch('public.nz_admin_report(text,date,date)',
  $a$      'alerts', (select count(*) from ev where type = any(v_alerts)),$a$,
  $b$      'alerts', (select coalesce(sum(n), 0) from ev where type = any(v_alerts)),$b$);
select nazaha._patch('public.nz_admin_report(text,date,date)',
  $a$              'students', (select count(*) from ss where ss.opened_by = a.id),
              'violations', (select count(*) from ss where ss.opened_by = a.id and violation),
              'decisions', (select count(*) from ev where ev.actor_id = a.id and ev.type like 'decision_%')) r$a$,
  $b$              'students', coalesce((select n from op where op.opened_by = a.id), 0),
              'violations', coalesce((select v from op where op.opened_by = a.id), 0),
              'decisions', (select coalesce(sum(n), 0) from ev where ev.actor_id = a.id and ev.type like 'decision_%')) r$b$);
select nazaha._patch('public.nz_admin_report(text,date,date)',
  $a$       select type, count(*) n from ev where type = any(v_alerts) or type like 'decision_%' group by type) q)$a$,
  $b$       select type, sum(n) n from ev group by type) q)$b$);

-- Compiling these one-off queries took ten times longer than running them.
alter function public.nz_admin_overview(text) set jit = off;
alter function public.nz_admin_report(text, date, date) set jit = off;

-- ================================================================ demo

-- Simulated students have no phone to report for them; without this they turn amber after three minutes.
select nazaha._patch('public.nz_session_state(text,uuid)',
  $a$  s := nazaha.proctor_session(c, p_session_id);
$a$,
  $b$  s := nazaha.proctor_session(c, p_session_id);
  if s.status <> 'ended' then
    update nazaha.session_students x set last_heartbeat_at = now() from nazaha.accounts a
    where x.session_id = s.id and a.id = x.account_id and a.is_demo and a.faculty = 'بوت' and x.last_status = 'screen_off';
  end if;
$b$);

-- An account still named in a remaining session stays: deleting it removed a student mid-demo, or
-- failed on the proctor who had checked students in and stopped the whole clean-up.
select nazaha._patch('nazaha.purge_demo()',
  $a$    and not exists (select 1 from nazaha.sessions s where s.opened_by = a.id);$a$,
  $b$    and not exists (select 1 from nazaha.sessions s where s.opened_by = a.id)
    and not exists (select 1 from nazaha.session_students x where x.account_id = a.id)
    and not exists (select 1 from nazaha.session_students x where x.checked_in_by = a.id);$b$);

-- Self-check: raises CHECK_OK on success, so every row it writes is rolled back.
do $t$
declare i uuid; ad uuid; p uuid; st uuid; ow text; ta text; tp text; ts text; r jsonb; s uuid;
begin
  begin
    insert into nazaha.institutions(code, name, bill_rate) values ('zz40', 'فحص', 0.125) returning id into i;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz40.test') returning id into ad;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true);
    ta := nazaha.issue_login(ad, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(ta);
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz40.test') returning id into p;
    tp := nazaha.issue_login(p, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'student', 'طالب', 's@zz40.test') returning id into st;

    r := public.nz_admin_import_students(ta, '[{"number":"1","name":"أ","email":"s@zz40.test"},{"number":"2","name":"ب","email":"s@zz40.test"}]');
    if (r->>'new')::int <> 1 or r->'email_taken' <> '["2"]' or (select university_number from nazaha.accounts where id = st) is distinct from '1' then
      raise exception 'import: %', r; end if;

    ts := nazaha.issue_login(st, '{}')->>'token';
    s := (public.nz_session_open(tp, null, 'م', 'ق', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s),
      (select id from nazaha.devices where account_id = st), null);
    perform public.nz_session_start(tp, s);
    update nazaha.sessions set created_at = now() - interval '15 hours' where id = s;
    if public.nz_student_state(ts)->'session'->>'id' is distinct from s::text then raise exception 'long session lost'; end if;
    perform public.nz_session_end(tp, s); perform public.nz_session_end(tp, s);
    if (select count(*) from nazaha.events where session_id = s and type = 'session_ended') <> 1 then raise exception 'ended twice'; end if;

    -- 01:00 in Amman on 2 June is still 1 June in UTC.
    update nazaha.sessions set created_at = '2026-06-01 22:00+00' where id = s;
    if nazaha.active_students(i, '2026-06-02', '2026-06-02') <> 1 or nazaha.active_students(i, '2026-06-01', '2026-06-01') <> 0 then
      raise exception 'billing day'; end if;
    if (public.nz_admin_report(ta, '2026-06-02', '2026-06-02')->'totals'->>'students')::int <> 1 then raise exception 'report'; end if;
    perform public.nz_admin_overview(ta);

    insert into nazaha.platform_owners(email) values ('o@zz40.test');
    ow := nazaha.new_token();
    insert into nazaha.owner_sessions(token_hash, email, expires_at) values (nazaha.hash_token(ow), 'o@zz40.test', now() + interval '1 hour');
    if (public.nz_owner_issue_invoice(ow, i, '2026-06-01', '2026-06-30')->>'amount')::numeric <> 0.13 then raise exception 'amount'; end if;
    begin perform public.nz_owner_issue_invoice(ow, i, '2026-06-30', '2026-07-30'); raise exception 'billed twice';
    exception when others then if sqlerrm <> 'NZ_INVOICE_EXISTS' then raise; end if; end;

    perform public.nz_delete_account(tp);
    perform public.nz_admin_upsert_staff(ta, null, 'مراقب', 'p@zz40.test', '');
    if not exists (select 1 from nazaha.accounts where id = p and active and deleted_at is null) then raise exception 'staff not restored'; end if;
    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
