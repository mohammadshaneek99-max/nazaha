-- 033: per-institution security test mode.
--
-- A deliberate, owner-controlled weakness for evaluating outside security
-- testers: while `settings.security_test` is true, a checked-in student whose
-- phone has stopped sending heartbeats (airplane mode) is shown as compliant
-- (`ready` / `asleep`) for the whole session instead of offline / asleep_check.
--
-- Must be off for any institution running real exams. The institution's own
-- admins see a notice while it is on, and only the platform owner can toggle it.

create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path to '' as $$
declare d text;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_from in d) = 0 then raise exception 'PATCH_MISS % : %', p_fn, p_from; end if;
  execute replace(d, p_from, p_to);
end $$;

create or replace function nazaha.security_test_on(p_institution uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((settings->>'security_test')::boolean, false)
  from nazaha.institutions where id = p_institution
$$;
revoke all on function nazaha.security_test_on(uuid) from public, anon, authenticated;

select nazaha._patch('nazaha.student_status(nazaha.session_students,nazaha.sessions)'::regprocedure,
  $a$  if ss.state = 'powered_off' then return 'powered_off'; end if;$a$,
  $b$  if ss.state = 'powered_off' then return 'powered_off'; end if;
  if nazaha.security_test_on(s.institution_id)
     and (ss.last_heartbeat_at is null or ss.last_heartbeat_at < now() - interval '30 seconds') then
    return case when s.status = 'preparing' then 'ready' else 'asleep' end;
  end if;$b$);

select nazaha._patch('public.nz_owner_overview(text,date,date)'::regprocedure,
  $a$'ms_enabled', coalesce(array_length(i.ms_tenant_ids,1),0) > 0,$a$,
  $b$'ms_enabled', coalesce(array_length(i.ms_tenant_ids,1),0) > 0,
        'security_test', coalesce((i.settings->>'security_test')::boolean, false),$b$);

select nazaha._patch('public.nz_admin_overview(text)'::regprocedure,
  $a$    'server_now', now(),$a$,
  $b$    'server_now', now(),
    'security_test', nazaha.security_test_on(c.institution_id),$b$);

create or replace function public.nz_owner_set_security_test(p_token text, p_institution uuid, p_enabled boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  perform nazaha.owner_auth(p_token);
  update nazaha.institutions
  set settings = coalesce(settings, '{}'::jsonb) || jsonb_build_object('security_test', coalesce(p_enabled, false))
  where id = p_institution;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = '22023'; end if;
  return jsonb_build_object('security_test', coalesce(p_enabled, false));
end $$;
grant execute on function public.nz_owner_set_security_test(text, uuid, boolean) to anon, authenticated;

drop function nazaha._patch(regprocedure, text, text);

-- Enabled for the demo and HU institutions while no real exams run.
update nazaha.institutions
set settings = coalesce(settings, '{}'::jsonb) || jsonb_build_object('security_test', true)
where code in ('demo', 'hu');

-- Self-check: raises CHECK_OK on success, so every row it writes is rolled back.
do $$
declare v_inst uuid; v_acc uuid; v_sess uuid; v_tp text; r jsonb; v_on text; v_off text;
begin
  begin
    select id into v_inst from nazaha.institutions where code = 'demo';
    v_tp := public.nz_demo_login('proctor', '{}')->>'token';
    r := public.nz_session_open(v_tp, null, 'فحص 33', 'قاعة 33', 60);
    v_sess := coalesce((r->>'id')::uuid, (r->'session'->>'id')::uuid);
    insert into nazaha.accounts(institution_id, role, university_number, full_name)
    values (v_inst, 'student', '8033001', 'فحص 33') returning id into v_acc;
    insert into nazaha.session_students(session_id, account_id, seat, ble_id, state, checked_in_at)
    values (v_sess, v_acc, 'A1', 33001, 'checked_in', now() - interval '10 minutes');
    perform public.nz_session_start(v_tp, v_sess);

    select nazaha.student_status(x, s) into v_on from nazaha.session_students x, nazaha.sessions s
    where x.session_id = v_sess and s.id = v_sess and x.account_id = v_acc;
    if v_on <> 'asleep' then raise exception 'test mode on: expected asleep, got %', v_on; end if;

    update nazaha.institutions set settings = settings || '{"security_test": false}' where id = v_inst;
    select nazaha.student_status(x, s) into v_off from nazaha.session_students x, nazaha.sessions s
    where x.session_id = v_sess and s.id = v_sess and x.account_id = v_acc;
    if v_off = 'asleep' then raise exception 'test mode off: still asleep'; end if;

    begin
      perform public.nz_owner_set_security_test('bad-token', v_inst, true);
      raise exception 'toggle without owner token';
    exception when others then
      if sqlerrm = 'toggle without owner token' then raise; end if;
    end;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $$;
