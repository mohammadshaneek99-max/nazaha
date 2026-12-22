-- A whole exam through the functions the app calls, in a university of its own. Everything is rolled back.
do $t$
declare
  i uuid; acc uuid; acc2 uuid; dev uuid; dev2 uuid; sess uuid;
  t_student text; t_student2 text; t_proctor text; t_admin text;
  r jsonb; ps jsonb; sec text; v_code text; v_step bigint; v_mac text; n int;
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('e2e', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, password_hash)
      values (i, 'student', '1001', 'طالب أول', extensions.crypt('Student123', extensions.gen_salt('bf', 4))) returning id into acc;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '1002', 'طالب ثاني') returning id into acc2;
    insert into nazaha.accounts(institution_id, role, full_name, email, password_hash)
      values (i, 'proctor', 'مراقب', 'p@e2e.test', extensions.crypt('Proctor123', extensions.gen_salt('bf', 4)));
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@e2e.test');
    insert into nazaha.admin_totp(account_id, secret, enabled) select id, '\x00', true from nazaha.accounts where institution_id = i and role = 'admin';

    -- Sign-in and activation
    r := public.nz_login('e2e', '1001', 'Student123', '{"platform":"android","model":"Pixel"}');
    t_student := r->>'token'; dev := (r->'device'->>'id')::uuid; sec := r->'device'->>'qr_secret';
    if t_student is null then raise exception 'student login FAIL %', r; end if;
    if public.nz_login('e2e', '1001', 'wrong-pass', '{}')->>'error' is distinct from 'NZ_BAD_LOGIN' then raise exception 'bad password FAIL'; end if;
    t_proctor := public.nz_login('e2e', 'p@e2e.test', 'Proctor123', '{"platform":"ios"}')->>'token';
    if t_proctor is null then raise exception 'proctor login FAIL'; end if;
    select nazaha.issue_login(id, '{"platform":"web"}')->>'token' into t_admin from nazaha.accounts where institution_id = i and role = 'admin';
    update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(t_admin);
    v_code := public.nz_admin_issue_codes(t_admin, acc2)->'codes'->0->>'code';
    if public.nz_activate('e2e', '1002', '0000000000', 'Student123', '{}')->>'error' is distinct from 'NZ_BAD_ACTIVATION' then raise exception 'wrong code FAIL'; end if;
    r := public.nz_activate('e2e', '1002', v_code, 'Student123', '{"platform":"ios"}');
    t_student2 := r->>'token'; dev2 := (r->'device'->>'id')::uuid;
    if t_student2 is null then raise exception 'activation FAIL %', r; end if;
    if public.nz_student_state(t_student, 80, 'idle', false, true)->'session' <> 'null'::jsonb then raise exception 'no session FAIL'; end if;

    -- Opening the hall
    begin perform public.nz_session_open(t_student, null, 'x', 'y', 60); raise exception 'student opens session FAIL';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;
    sess := (public.nz_session_open(t_proctor, null, 'تحليل عددي', 'قاعة 204', 60)->>'id')::uuid;

    -- Check-in by QR, as QrToken builds it
    v_step := floor(extract(epoch from now()) / 15);
    v_mac := left(encode(extensions.hmac(convert_to(dev || '.' || v_step, 'UTF8'), decode(sec, 'hex'), 'sha256'), 'hex'), 16);
    r := public.nz_checkin(t_proctor, sess, 'NZ1.' || dev || '.' || v_step || '.' || v_mac, 'C-14');
    if r->>'full_name' <> 'طالب أول' then raise exception 'QR check-in FAIL %', r; end if;
    begin perform public.nz_checkin(t_proctor, sess, 'NZ1.' || dev || '.' || v_step || '.0000000000000000'); raise exception 'forged QR FAIL';
    exception when others then if sqlerrm <> 'NZ_BAD_QR' then raise; end if; end;
    v_mac := left(encode(extensions.hmac(convert_to(dev || '.' || (v_step - 8), 'UTF8'), decode(sec, 'hex'), 'sha256'), 'hex'), 16);
    begin perform public.nz_checkin(t_proctor, sess, 'NZ1.' || dev || '.' || (v_step - 8) || '.' || v_mac); raise exception 'expired QR FAIL';
    exception when others then if sqlerrm <> 'NZ_BAD_QR' then raise; end if; end;
    v_code := nazaha.manual_code(dev2, floor(extract(epoch from now()) / 60)::bigint);
    r := public.nz_checkin_manual(t_proctor, sess, '1002', v_code, 'C-15');
    if r->>'full_name' <> 'طالب ثاني' then raise exception 'manual check-in FAIL %', r; end if;

    -- Sweep and excuse
    perform public.nz_sweep(t_proctor, sess, acc2, 'detected', '{"mag":68}');
    ps := public.nz_session_state(t_proctor, sess);
    if ps->'students'->0->>'status' <> 'device_detected' then raise exception 'sweep FAIL %', ps->'students'->0; end if;
    perform public.nz_decide(t_proctor, sess, acc2, 'excuse', 'سماعة طبية');
    ps := public.nz_session_state(t_proctor, sess);
    if (ps->'counts'->>'red')::int <> 0 then raise exception 'excuse FAIL %', ps->'counts'; end if;

    -- Exam running
    if public.nz_session_start(t_proctor, sess)->>'ends_at' is null then raise exception 'start FAIL'; end if;
    r := public.nz_student_state(t_student, 77, 'locked', true, true);
    if r->'session'->>'status' <> 'running' or r->'me'->>'status' <> 'locked' then raise exception 'running FAIL %', r; end if;
    begin perform public.nz_login('e2e', '1001', 'Student123', '{"platform":"android"}'); raise exception 'device switch FAIL';
    exception when others then if sqlerrm <> 'NZ_IN_EXAM' then raise; end if; end;
    perform public.nz_student_event(t_student, 'exit_attempt', '{}', 76);
    ps := public.nz_session_state(t_proctor, sess);
    if not ps->'students' @> '[{"status":"exit_attempt"}]' then raise exception 'exit attempt FAIL %', ps->'counts'; end if;
    perform public.nz_decide(t_proctor, sess, acc, 'reactivate');
    if not (public.nz_student_state(t_student, 76, 'unlocked', false, true)->'me'->>'relock')::boolean then raise exception 'relock FAIL'; end if;
    if (public.nz_student_state(t_student, 76, 'locked', true, true)->'me'->>'relock')::boolean then raise exception 'relock cleared FAIL'; end if;

    -- Switching off with permission
    perform public.nz_student_event(t_student, 'power_request', '{}', 40);
    if not public.nz_session_state(t_proctor, sess)->'students' @> '[{"status":"power_requested"}]' then raise exception 'power request FAIL'; end if;
    perform public.nz_decide(t_proctor, sess, acc, 'approve_power');
    if not public.nz_session_state(t_proctor, sess)->'students' @> '[{"status":"powered_off"}]' then raise exception 'power approval FAIL'; end if;

    -- Bluetooth relay, violation, admin view
    n := public.nz_ble_seen(t_proctor, sess, '[{"b":2,"bat":55,"f":3}]');
    if n <> 1 then raise exception 'relay FAIL %', n; end if;
    perform public.nz_decide(t_proctor, sess, acc2, 'violation', 'هاتف ثانٍ');
    if public.nz_session_state(t_proctor, sess)->'students'->0->>'status' <> 'violation' then raise exception 'violation FAIL'; end if;
    if jsonb_array_length(public.nz_admin_overview(t_admin)->'running') <> 1 then raise exception 'overview FAIL'; end if;
    if jsonb_array_length(public.nz_admin_list(t_admin, 'log', 'violations')) < 1 then raise exception 'violations log FAIL'; end if;
    begin perform public.nz_admin_overview(t_proctor); raise exception 'proctor in admin FAIL';
    exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise; end if; end;

    perform public.nz_session_end(t_proctor, sess);
    r := public.nz_student_state(t_student, 70, 'locked', true, true);
    if r->'session'->>'status' <> 'ended' then raise exception 'end FAIL %', r; end if;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $t$;
