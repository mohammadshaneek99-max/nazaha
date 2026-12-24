-- The proctor's side: security test mode made visible, hall release, summary, "no phone". Everything is rolled back.
do $t$
declare
  i uuid; i2 uuid; p1 uuid; p2 uuid; p3 uuid; st uuid; su uuid; sv uuid; sw uuid;
  tp text; tq text; tx text; ts text; tu text; tv text; own text; d1 uuid; d2 uuid; d3 uuid;
  s1 uuid; s2 uuid; sx uuid; ex uuid; r jsonb; v text;
  ten text := '51515151-2222-3333-4444-555555555555';
begin
  begin
    insert into nazaha.institutions(code, name, login_method, email_domain, ms_tenant_ids)
      values ('zz51', 'جامعة فحص', 'password', 'zz51.test', array[ten]) returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz51b', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.platform_owners(email, full_name) values ('owner@zz51.test', 'مالك');
    own := public.nz_owner_issue('owner@zz51.test', 'web', ten, '51515151-1111-1111-1111-111111111111')->>'owner_token';
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب أول', 'p1@zz51.test') returning id into p1;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب ثاني', 'p2@zz51.test') returning id into p2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'proctor', 'مراقب غريب', 'p@zz51b.test') returning id into p3;
    tp := nazaha.issue_login(p1, '{}')->>'token'; tq := nazaha.issue_login(p2, '{}')->>'token'; tx := nazaha.issue_login(p3, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5101', 'أ') returning id into st;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5102', 'ب') returning id into su;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5103', 'ج') returning id into sv;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5104', 'د') returning id into sw;
    r := nazaha.issue_login(st, '{"platform":"ios"}'); ts := r->>'token'; d1 := (r->'device'->>'id')::uuid;
    r := nazaha.issue_login(su, '{"platform":"ios"}'); tu := r->>'token'; d2 := (r->'device'->>'id')::uuid;
    r := nazaha.issue_login(sv, '{"platform":"ios"}'); tv := r->>'token'; d3 := (r->'device'->>'id')::uuid;
    update nazaha.institutions set settings = coalesce(settings, '{}'::jsonb) || '{"security_test": false}' where id in (i, i2);

    insert into nazaha.exams(institution_id, course_name, starts_at, duration_min) values (i, 'مادة مجدولة', now(), 60) returning id into ex;
    s1 := (public.nz_session_open(tp, ex)->>'id')::uuid;
    sx := (public.nz_session_open(tx, null, 'غريبة', 'قاعة', 60)->>'id')::uuid;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i2, 'student', '5201', 'هـ');
    perform public.nz_mark_no_device(tx, sx, '5201', null, null);

    -- ---------------------------------------------------------------- who may call
    begin perform public.nz_session_summary('bad', s1); raise exception 'summary: bad token';
    exception when others then if sqlerrm <> 'NZ_AUTH' then raise; end if; end;
    begin perform public.nz_session_summary(ts, s1); raise exception 'summary: student';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    begin perform public.nz_session_summary(tq, s1); raise exception 'summary: proctor outside the session';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    begin perform public.nz_session_summary(tx, s1); raise exception 'summary: other university';
    exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise; end if; end;
    begin perform public.nz_session_release_all('bad', s1, 'سبب'); raise exception 'release: bad token';
    exception when others then if sqlerrm <> 'NZ_AUTH' then raise; end if; end;
    begin perform public.nz_session_release_all(ts, s1, 'سبب'); raise exception 'release: student';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    begin perform public.nz_session_release_all(tq, s1, 'سبب'); raise exception 'release: proctor outside the session';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    begin perform public.nz_session_release_all(tx, s1, 'سبب'); raise exception 'release: other university';
    exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise; end if; end;
    begin perform public.nz_session_release_all(tp, s1, '  '); raise exception 'release: no reason';
    exception when others then if sqlerrm <> 'NZ_BAD_INPUT' then raise; end if; end;
    if has_function_privilege('public', 'public.nz_session_release_all(text,uuid,text)', 'execute')
       or has_function_privilege('public', 'public.nz_session_summary(text,uuid)', 'execute') then raise exception 'open to public'; end if;

    -- ---------------------------------------------------------------- home: exam marks
    r := public.nz_proctor_home(tp);
    if (select e->>'session' from jsonb_array_elements(r->'exams') e where e->>'id' = ex::text) <> 'preparing' then raise exception 'exam mark: %', r->'exams'; end if;
    if jsonb_array_length(r->'ended') <> 0 then raise exception 'ended list not empty'; end if;
    if exists (select 1 from jsonb_array_elements(public.nz_proctor_home(tx)->'exams') e where e->>'id' = ex::text) then raise exception 'exam leaked'; end if;

    -- ---------------------------------------------------------------- hall release before the start
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d1, null);
    perform public.nz_student_event(ts, 'screen_opened');
    r := public.nz_session_release_all(tp, s1, 'القاعة غلط');
    if (r->>'released')::int <> 1 then raise exception 'released: %', r; end if;
    if (select state || coalesce(alert, '') from nazaha.session_students where session_id = s1 and account_id = st) <> 'finished' then raise exception 'preparing release keeps alert'; end if;
    if (select status from nazaha.sessions where id = s1) <> 'preparing' then raise exception 'release ended the session'; end if;

    -- ---------------------------------------------------------------- no phone
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d1, null);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d2, null);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d3, null);
    if public.nz_find_student(tp, s1, '5104')->>'state' is not null then raise exception 'state of a student not in the hall'; end if;
    if public.nz_find_student(tp, s1, '5102')->>'state' <> 'checked_in' then raise exception 'state of a scanned student'; end if;
    perform public.nz_mark_no_device(tp, s1, '5104', null, 'ما معه جوال');
    perform public.nz_session_start(tp, s1);
    update nazaha.sessions set started_at = now() - interval '20 minutes' where id = s1;
    update nazaha.session_students set checked_in_at = now() - interval '25 minutes' where session_id = s1;
    -- A scanned student turned into "no phone" keeps his open alert for the record.
    perform public.nz_student_event(tu, 'exit_attempt');
    perform public.nz_mark_no_device(tp, s1, '5102', null, 'جواله خربان');
    if (select state || ':' || coalesce(alert, '') from nazaha.session_students where session_id = s1 and account_id = su) <> 'no_device:exit_attempt' then raise exception 'no phone wiped the alert'; end if;

    -- ---------------------------------------------------------------- security test mode
    if (public.nz_session_state(tp, s1)->>'security_test')::boolean or (public.nz_proctor_home(tp)->>'security_test')::boolean then raise exception 'flag on while off'; end if;
    begin perform public.nz_owner_set_security_test('bad', i, true); raise exception 'mode: bad owner token';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    begin perform public.nz_owner_set_security_test(tp, i, true); raise exception 'mode: proctor token';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    -- Refused for the university with a running hall; nothing changes.
    begin perform public.nz_owner_set_security_test(own, i, true); raise exception 'mode switched on during an exam';
    exception when others then if sqlerrm <> 'NZ_IN_EXAM' then raise; end if; end;
    if nazaha.security_test_on(i) then raise exception 'mode changed'; end if;
    -- Switching it off, and another university with no running hall, are not held back.
    perform public.nz_owner_set_security_test(own, i, false);
    perform public.nz_owner_set_security_test(own, i2, true);
    -- Each proctor sees his own university's flag.
    if not (public.nz_session_state(tx, sx)->>'security_test')::boolean or not (public.nz_proctor_home(tx)->>'security_test')::boolean then raise exception 'flag missing'; end if;
    if (public.nz_session_state(tp, s1)->>'security_test')::boolean or (public.nz_proctor_home(tp)->>'security_test')::boolean then raise exception 'flag leaked across universities'; end if;
    -- Already on: saying "on" again during an exam is not a change.
    perform public.nz_session_start(tx, sx);
    perform public.nz_owner_set_security_test(own, i2, true);
    perform public.nz_owner_set_security_test(own, i2, false);
    begin perform public.nz_owner_set_security_test(own, i2, true); raise exception 'mode back on during an exam';
    exception when others then if sqlerrm <> 'NZ_IN_EXAM' then raise; end if; end;
    -- A hall whose time is up no longer holds the switch.
    update nazaha.sessions set ends_at = now() - interval '1 minute' where id = sx;
    perform public.nz_owner_set_security_test(own, i2, true);
    perform public.nz_owner_set_security_test(own, i2, false);

    -- ---------------------------------------------------------------- a phone the hall never heard
    update nazaha.sessions set last_ble_scan_at = now() where id = s1;
    update nazaha.session_students set locked = true, screen_on = true, last_status = 'screen_on', last_heartbeat_at = now(), last_ble_at = null, excused_at = null
      where session_id = s1 and account_id = sv;
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and q.account_id = sv;
    if v <> 'unseen' then raise exception 'unseen: %', v; end if;

    -- ---------------------------------------------------------------- hall release during the exam
    perform public.nz_student_event(ts, 'screen_opened');
    perform public.nz_session_extend(tp, s1, 10);
    perform public.nz_decide(tp, s1, sv, 'release');
    r := public.nz_session_release_all(tp, s1, 'إنذار حريق');
    if (r->>'released')::int <> 1 then raise exception 'released during exam: %', r; end if;
    if (select count(*) from nazaha.session_students where session_id = s1 and state = 'finished') <> 2
       or (select state from nazaha.session_students where session_id = s1 and account_id = sw) <> 'no_device' then raise exception 'states after release'; end if;
    if (select alert from nazaha.session_students where session_id = s1 and account_id = st) is distinct from 'screen_opened' then raise exception 'release decided an alert'; end if;
    if (select status from nazaha.sessions where id = s1) <> 'running' then raise exception 'release ended the exam'; end if;
    if (select detail->>'status_before' from nazaha.events where session_id = s1 and account_id = st and type = 'decision_release' and (detail->>'hall')::boolean order by id desc limit 1) <> 'screen_opened'
       or (select count(*) from nazaha.events where session_id = s1 and type = 'hall_released' and actor_id = p1 and detail->>'reason' = 'إنذار حريق') <> 1 then raise exception 'release not on the record'; end if;
    -- The phones are free on their next report, and the exam goes on by scanning again.
    if public.nz_student_state(ts, 80, 'screen_on', false, true)->'student'->>'status' <> 'finished' then raise exception 'phone still held'; end if;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d1, null);
    if (select state from nazaha.session_students where session_id = s1 and account_id = st) <> 'checked_in' then raise exception 'rescan'; end if;

    -- ---------------------------------------------------------------- summary
    perform public.nz_decide(tp, s1, st, 'violation', 'شفته ماسك الجوال');
    r := public.nz_session_summary(tp, s1);
    if r->'session'->>'verify_code' is not null then raise exception 'code shown before the end'; end if;
    perform public.nz_session_end(tp, s1);
    r := public.nz_session_summary(tp, s1);
    if r->'session'->>'verify_code' <> (select verify_code from nazaha.sessions where id = s1) then raise exception 'code'; end if;
    if r->'counts' <> '{"students":4,"with_phone":2,"no_device":2,"violations":1,"excused":0,"open_alerts":1}'::jsonb then raise exception 'counts: %', r->'counts'; end if;
    if (r->>'left_early')::int <> 1 or (r->>'hall_releases')::int <> 2 or (r->>'extended_min')::int <> 10 then raise exception 'summary: %', r; end if;
    if r->'proctors' <> '["مراقب أول"]'::jsonb then raise exception 'proctors: %', r->'proctors'; end if;
    begin perform public.nz_session_release_all(tp, s1, 'بعد النهاية'); raise exception 'release after the end';
    exception when others then if sqlerrm <> 'NZ_SESSION_ENDED' then raise; end if; end;

    -- ---------------------------------------------------------------- home after the end
    r := public.nz_proctor_home(tp);
    if jsonb_array_length(r->'ended') <> 1 or r->'ended'->0->>'id' <> s1::text or (r->'ended'->0->>'open_alerts')::int <> 1 then raise exception 'ended list: %', r->'ended'; end if;
    if (select e->>'session' from jsonb_array_elements(r->'exams') e where e->>'id' = ex::text) <> 'ended' then raise exception 'exam mark after the end'; end if;
    if jsonb_array_length(public.nz_proctor_home(tq)->'ended') <> 0 then raise exception 'ended session shown to a proctor who was not in it'; end if;
    if exists (select 1 from jsonb_array_elements(public.nz_proctor_home(tx)->'ended') e where e->>'id' = s1::text) then raise exception 'ended session leaked across universities'; end if;
    -- A second hall for the same exam: the open one is what the tile reports.
    s2 := (public.nz_session_open(tq, ex)->>'id')::uuid;
    if (select e->>'session' from jsonb_array_elements(public.nz_proctor_home(tq)->'exams') e where e->>'id' = ex::text) <> 'preparing' then raise exception 'exam mark prefers the open hall'; end if;
    update nazaha.sessions set ended_at = now() - interval '13 hours' where id = s1;
    if jsonb_array_length(public.nz_proctor_home(tp)->'ended') <> 0 then raise exception 'yesterday''s session still listed'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
