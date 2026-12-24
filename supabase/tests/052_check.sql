-- 052 changes how two functions work, not what they answer. The hall list is compared, field for
-- field, with the previous definition rebuilt from the live one; expiry is checked rule by rule.
-- Everything is rolled back.
do $t$
declare
  i uuid; pr uuid; tp text; s uuid; s_prep uuid; s_empty uuid; s_due uuid; s_old uuid; st uuid; d uuid;
  n int := 0; r jsonb; ref jsonb; def text; v record;
begin
  begin
    def := pg_get_functiondef('public.nz_session_state(text,uuid)'::regprocedure);
    if position('cross join lateral (select nazaha.student_status(ss, s) as status offset 0) t' in def) = 0 then
      raise exception '052 is not applied';
    end if;
    def := replace(def, 'FUNCTION public.nz_session_state(', 'FUNCTION pg_temp.nz_session_state_ref(');
    def := replace(def, $a$'[]'::jsonb),
         count(*) filter (where x.rank = 0), count(*) filter (where x.status in ('locked','asleep','ready'))
    into v_students, v_red, v_locked$a$, $b$'[]'::jsonb) into v_students$b$);
    def := replace(def, 'select nazaha.status_rank(t.status) as rank, t.status, ss.seat,',
                        'select nazaha.status_rank(nazaha.student_status(ss, s)) as rank, ss.seat,');
    def := replace(def, $a$'status', t.status,$a$, $b$'status', nazaha.student_status(ss, s),$b$);
    def := replace(def, 'cross join lateral (select nazaha.student_status(ss, s) as status offset 0) t', '');
    def := replace(def, $a$'red', v_red, 'locked', v_locked));$a$,
      $b$'red', (select count(*) from jsonb_array_elements(v_students) e where nazaha.status_rank(e->>'status') = 0),
      'locked', (select count(*) from jsonb_array_elements(v_students) e where e->>'status' in ('locked','asleep','ready'))));$b$);
    if def ~ 't\.status|, v_red' then raise exception 'reference still holds the new code'; end if;
    execute def;

    insert into nazaha.institutions(code, name, login_method) values ('zz52', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz52.test') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    s := (public.nz_session_open(tp, null, 'مادة', 'قاعة', 60)->>'id')::uuid;
    s_prep := (public.nz_session_open(tp, null, 'مادة ثانية', 'قاعة ثانية', 60)->>'id')::uuid;
    s_empty := (public.nz_session_open(tp, null, 'مادة ثالثة', 'قاعة ثالثة', 60)->>'id')::uuid;
    update nazaha.sessions set status = 'running', started_at = now() - interval '20 minutes',
      ends_at = now() + interval '40 minutes', last_ble_scan_at = now() where id = s;

    -- One student per status the list can show, in both halls.
    for v in
      select * from (values
        ('locked',       'checked_in',      null,            false, true,  true,  0,    0,    90, null,         'locked'),
        ('asleep',       'checked_in',      null,            false, true,  false, 0,    0,    80, null,         'screen_off'),
        ('asleep check', 'checked_in',      null,            false, true,  false, 400,  400,  70, null,         'screen_off'),
        ('offline',      'checked_in',      null,            false, true,  true,  120,  120,  60, null,         'locked'),
        ('battery dead', 'checked_in',      null,            false, true,  true,  120,  120,  2,  null,         'locked'),
        ('not locked',   'checked_in',      null,            false, false, true,  0,    0,    50, null,         'open'),
        ('unseen',       'checked_in',      null,            false, true,  true,  0,    600,  40, null,         'locked'),
        ('alert',        'checked_in',      'exit_attempt',  false, true,  true,  0,    0,    30, null,         'locked'),
        ('violation',    'checked_in',      'screen_opened', true,  true,  true,  0,    0,    20, null,         'locked'),
        ('warning',      'checked_in',      null,            false, true,  true,  0,    0,    95, 'phone_moved', 'locked'),
        ('power asked',  'power_requested', null,            false, true,  true,  0,    0,    85, null,         'locked'),
        ('powered off',  'powered_off',     null,            false, true,  true,  300,  300,  75, null,         'shutdown'),
        ('no device',    'no_device',       null,            false, false, null,  null, null, null, null,       null),
        ('finished',     'finished',        null,            false, true,  true,  0,    0,    65, null,         'locked')
      ) as x(name, state, alert, violation, locked, screen_on, hb_ago, ble_ago, battery, warning, last_status)
    loop
      n := n + 1;
      insert into nazaha.accounts(institution_id, role, university_number, full_name)
      values (i, 'student', '52' || n, v.name) returning id into st;
      d := (nazaha.issue_login(st, '{"platform":"ios","model":"iPhone 15"}')->'device'->>'id')::uuid;
      if v.name = 'asleep' then insert into nazaha.medical_exceptions(account_id, note, created_by) values (st, 'ملاحظة', pr); end if;
      insert into nazaha.session_students(session_id, account_id, device_id, seat, ble_id, state, alert, alert_at, violation,
        locked, screen_on, last_heartbeat_at, last_ble_at, last_battery, warning, warning_at, last_status, checked_in_at,
        power_approved_at)
      select x, st, case when v.state <> 'no_device' then d end, case when n % 3 = 0 then 'A' || n end, n, v.state, v.alert,
        case when v.alert is not null then now() - interval '1 minute' end, v.violation, v.locked, v.screen_on,
        now() - v.hb_ago * interval '1 second', now() - v.ble_ago * interval '1 second', v.battery, v.warning,
        case when v.warning is not null then now() - interval '30 seconds' end, v.last_status, now() - interval '25 minutes',
        case when v.state = 'powered_off' then now() - interval '5 minutes' end
      from unnest(array[s, s_prep]) x;
    end loop;

    r := public.nz_session_state(tp, s);
    ref := pg_temp.nz_session_state_ref(tp, s);
    if r <> ref then raise exception 'running hall differs: % <> %', r->'counts', ref->'counts'; end if;
    if (select count(distinct e->>'status') from jsonb_array_elements(r->'students') e) < 12 then
      raise exception 'scenario too narrow: %', (select jsonb_agg(distinct e->>'status') from jsonb_array_elements(r->'students') e);
    end if;
    if (r->'counts'->>'total')::int <> n or (r->'counts'->>'red')::int < 4 or (r->'counts'->>'locked')::int < 2 then
      raise exception 'counts: %', r->'counts';
    end if;
    -- Byte for byte as well: the phone parses the text, not the jsonb.
    if r::text <> ref::text then raise exception 'running hall text differs'; end if;

    if public.nz_session_state(tp, s_prep) <> pg_temp.nz_session_state_ref(tp, s_prep) then raise exception 'preparing hall differs'; end if;
    r := public.nz_session_state(tp, s_empty);
    if r <> pg_temp.nz_session_state_ref(tp, s_empty) or r->'counts' <> '{"total":0,"red":0,"locked":0}'::jsonb then
      raise exception 'empty hall: %', r->'counts';
    end if;
    -- With the security test on, silence reads as asleep: another branch of the status.
    update nazaha.institutions set settings = '{"security_test": true}' where id = i;
    if public.nz_session_state(tp, s) <> pg_temp.nz_session_state_ref(tp, s) then raise exception 'security-test hall differs'; end if;
    update nazaha.institutions set settings = '{}' where id = i;
    perform public.nz_session_end(tp, s);
    if public.nz_session_state(tp, s) <> pg_temp.nz_session_state_ref(tp, s) then raise exception 'ended hall differs'; end if;

    -- Expiry: a running exam past its end closes at its end time, a forgotten preparing one closes now,
    -- and nothing else is touched.
    s_due := (public.nz_session_open(tp, null, 'انتهى وقتها', 'قاعة', 60)->>'id')::uuid;
    update nazaha.sessions set status = 'running', started_at = now() - interval '70 minutes',
      ends_at = now() - interval '10 minutes' where id = s_due;
    s_old := (public.nz_session_open(tp, null, 'منسية', 'قاعة', 60)->>'id')::uuid;
    update nazaha.sessions set created_at = now() - interval '13 hours' where id = s_old;
    perform nazaha.expire_sessions();
    if (select status <> 'ended' or ended_at <> ends_at from nazaha.sessions where id = s_due) then raise exception 'due exam not closed at its end'; end if;
    if (select status <> 'ended' or ended_at <> now() from nazaha.sessions where id = s_old) then raise exception 'forgotten exam not closed'; end if;
    if (select status from nazaha.sessions where id = s_prep) <> 'preparing' then raise exception 'fresh preparing exam closed'; end if;
    if (select status from nazaha.sessions where id = s_empty) <> 'preparing' then raise exception 'empty preparing exam closed'; end if;
    -- Called by the polls as before, and still closed to clients.
    if has_function_privilege('anon', 'nazaha.expire_sessions()', 'execute') then raise exception 'expire_sessions open to anon'; end if;
    if (select not prosecdef or proconfig <> array['search_path=""'] from pg_proc where oid = 'nazaha.expire_sessions()'::regprocedure) then
      raise exception 'expire_sessions lost its settings';
    end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
