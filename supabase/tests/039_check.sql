-- Warnings, event ids, power-off approval, hall changes and sign-in limits. Everything is rolled back.
do $t$
declare
  i uuid; ta text; ta2 text; tp text; tq text; ts text; tu text; r jsonb; s1 uuid; s2 uuid; st uuid; su uuid; d1 uuid; d2 uuid; x nazaha.session_students; v text;
  eid text := gen_random_uuid()::text; n int;
begin
  begin
    insert into nazaha.institutions(code, name) values ('zz40', 'جامعة فحص') returning id into i;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz40.test') returning id into st;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (st, '\x00', true);
    ta := nazaha.issue_login(st, '{}')->>'token'; ta2 := nazaha.issue_login(st, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(ta);
    insert into nazaha.accounts(institution_id, role, full_name, email, password_hash)
      values (i, 'proctor', 'مراقب', 'p@zz40.test', extensions.crypt('Password1', extensions.gen_salt('bf', 4))) returning id into st;
    tp := nazaha.issue_login(st, '{}')->>'token'; tq := nazaha.issue_login(st, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '1', 'أ') returning id into st;
    r := nazaha.issue_login(st, '{"platform":"android","model":"<img src=x onerror=alert(1)>"}'); ts := r->>'token'; d1 := (r->'device'->>'id')::uuid;
    if (select model from nazaha.devices where id = d1) ~ '[<>]' then raise exception 'X1 FAIL markup in model'; end if;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '2', 'ب') returning id into su;
    r := nazaha.issue_login(su, '{"platform":"ios"}'); tu := r->>'token'; d2 := (r->'device'->>'id')::uuid;

    s1 := (public.nz_session_open(tp, null, 'م1', 'ق1', 60)->>'id')::uuid;
    s2 := (public.nz_session_open(tp, null, 'م2', 'ق2', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d1, null);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d2, null);

    -- A1: admin without the second step has no hall he did not join
    begin perform public.nz_session_state(ta2, s1); raise exception 'A1 FAIL';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'A1 FAIL %', sqlerrm; end if; end;
    perform public.nz_session_state(ta, s1);

    perform public.nz_session_start(tp, s1);
    update nazaha.sessions set started_at = now() - interval '10 minutes' where id = s1;
    update nazaha.session_students set checked_in_at = now() - interval '15 minutes' where session_id = s1;

    -- W1: a warning is amber, disappears when checked, and never replaces a red alert
    perform public.nz_student_state(ts, 80, 'screen_off', true, false);
    perform public.nz_student_event(ts, 'phone_moved');
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and account_id = st;
    if v <> 'phone_moved' or nazaha.status_rank(v) <> 1 then raise exception 'W1 FAIL %', v; end if;
    perform public.nz_decide(tp, s1, st, 'checked');
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and account_id = st;
    if v <> 'asleep' then raise exception 'W1b FAIL %', v; end if;
    -- W2: a lesser alert does not wipe a red one; scanning again does not either
    perform public.nz_student_event(ts, 'screen_opened');
    perform public.nz_student_event(ts, 'lock_failed');
    perform public.nz_student_event(ts, 'camera_opened');
    perform public.nz_student_state(ts, 80, 'locked', true, true);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d1, null);
    select alert into v from nazaha.session_students where session_id = s1 and account_id = st;
    if v is distinct from 'screen_opened' then raise exception 'W2 FAIL %', v; end if;
    -- W3: the same event twice is stored once and cannot reopen a settled alert
    perform public.nz_student_event(ts, 'exit_attempt', jsonb_build_object('eid', eid));
    perform public.nz_decide(tp, s1, st, 'excuse');
    perform public.nz_student_event(ts, 'exit_attempt', jsonb_build_object('eid', eid));
    if (select alert from nazaha.session_students where session_id = s1 and account_id = st) is not null then raise exception 'W3 FAIL'; end if;
    -- W4: an excuse does not last for the whole exam
    update nazaha.session_students set excused_at = now() - interval '11 minutes', last_heartbeat_at = now() - interval '1 hour', last_status = 'screen_off' where session_id = s1 and account_id = st;
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and account_id = st;
    if v <> 'asleep_check' then raise exception 'W4 FAIL %', v; end if;
    -- W5: offline, the beacon says the screen is on
    select ble_id into n from nazaha.session_students where session_id = s1 and account_id = st;
    perform public.nz_ble_seen(tp, s1, jsonb_build_array(jsonb_build_object('b', n, 'bat', 70, 'f', 2)));
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and account_id = st;
    if v <> 'not_locked' then raise exception 'W5 FAIL %', v; end if;

    -- P1: an approved power-off survives heartbeats, reaches the phone and is not an alert
    perform public.nz_student_event(tu, 'power_request');
    perform public.nz_decide(tp, s1, su, 'approve_power');
    r := public.nz_student_state(tu, 60, 'locked', true, true);
    if not (r->'me'->>'power_approved')::boolean then raise exception 'P1 FAIL %', r; end if;
    perform public.nz_student_event(tu, 'shutdown');
    select * into x from nazaha.session_students where session_id = s1 and account_id = su;
    if x.alert is not null or x.state <> 'powered_off' then raise exception 'P1b FAIL %', x.alert; end if;
    perform public.nz_student_event(tu, 'boot_locked');
    -- P2: the phone cannot approve its own reboot
    update nazaha.events set at = at - interval '10 minutes' where account_id = su and type = 'boot_locked';
    perform public.nz_student_event(tu, 'boot_locked', '{"approved":true}');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is distinct from 'unexpected_shutdown' then raise exception 'P2 FAIL'; end if;
    perform public.nz_decide(tp, s1, su, 'reactivate');
    -- P3: an empty battery is not cheating
    update nazaha.session_students set last_battery = 2 where session_id = s1 and account_id = su;
    perform public.nz_student_event(tu, 'shutdown');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is not null then raise exception 'P3 FAIL'; end if;

    -- H1: released in one hall, welcome in the next; an old event stays with the old exam
    begin perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s2), d2, null); raise exception 'H1 FAIL';
    exception when others then if sqlerrm <> 'NZ_IN_OTHER_SESSION' then raise exception 'H1 FAIL %', sqlerrm; end if; end;
    perform public.nz_decide(tp, s1, su, 'release');
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s2), d2, null);
    perform public.nz_session_start(tp, s2);
    perform public.nz_student_event(tu, 'exit_attempt', '{}', null, now() - interval '5 minutes');
    if (select alert from nazaha.session_students where session_id = s2 and account_id = su) is not null then raise exception 'H1b FAIL'; end if;
    -- H2: a late event says so
    if not exists (select 1 from nazaha.events where account_id = su and type = 'exit_attempt' and detail->>'late' = 'true') then raise exception 'H2 FAIL'; end if;

    -- R1: undecided alert is still visible once the exam is over; the record then closes
    perform public.nz_student_event(ts, 'screen_opened');
    perform public.nz_session_end(tp, s1);
    if not exists (select 1 from jsonb_array_elements(public.nz_admin_session_detail(ta, s1)->'students') q where q->>'open_alert' = 'screen_opened') then raise exception 'R1 FAIL'; end if;
    perform public.nz_decide(tp, s1, st, 'violation');
    update nazaha.sessions set ended_at = now() - interval '31 minutes' where id = s1;
    begin perform public.nz_decide(tp, s1, st, 'clear_violation'); raise exception 'R2 FAIL';
    exception when others then if sqlerrm <> 'NZ_SESSION_ENDED' then raise exception 'R2 FAIL %', sqlerrm; end if; end;
    begin perform public.nz_set_seat(tp, s1, st, '9'); raise exception 'R3 FAIL';
    exception when others then if sqlerrm <> 'NZ_SESSION_ENDED' then raise exception 'R3 FAIL %', sqlerrm; end if; end;

    -- L1: a new password signs the other phone out
    perform public.nz_change_password(tp, 'Password1', 'Password2');
    perform nazaha.auth(tp);
    begin perform nazaha.auth(tq); raise exception 'L1 FAIL';
    exception when others then if sqlerrm <> 'NZ_AUTH' then raise exception 'L1 FAIL %', sqlerrm; end if; end;
    -- L2: failures from one address do not lock out another
    perform set_config('request.headers', '{"cf-connecting-ip":"1.1.1.1"}', true);
    for n in 1..8 loop perform public.nz_login('zz40', 'p@zz40.test', 'bad'); end loop;
    begin perform public.nz_login('zz40', 'p@zz40.test', 'Password2'); raise exception 'L2 FAIL';
    exception when others then if sqlerrm <> 'NZ_RATE' then raise exception 'L2 FAIL %', sqlerrm; end if; end;
    perform set_config('request.headers', '{"cf-connecting-ip":"2.2.2.2"}', true);
    if public.nz_login('zz40', 'p@zz40.test', 'Password2')->>'token' is null then raise exception 'L2b FAIL'; end if;
    -- B1: billing rows are accepted
    insert into nazaha.events(type, source) values ('billing_set', 'owner');
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $t$;
