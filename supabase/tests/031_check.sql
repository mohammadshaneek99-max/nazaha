-- Hall statuses, medical notes, the second step for admins and owner binding.
-- Needs the `demo` institution. Everything is rolled back.
do $t$
declare inst uuid; tp text; tp2 text; o jsonb; sid uuid; sid2 uuid; st uuid; st2 uuid; adm uuid; ta text; r jsonb; tok text; ow text; own_ten text := '99999999-2222-3333-4444-555555555555'; s nazaha.sessions; ss nazaha.session_students;
begin
  begin
    -- The trial sign-in follows its switch (042); the switch goes back with the rollback.
    insert into nazaha.app_config(key, value) values ('demo_button', '{"enabled": true}')
      on conflict (key) do update set value = excluded.value;
    select id into inst from nazaha.institutions where code='demo';
    update nazaha.institutions set settings = settings - 'security_test' where id = inst;
    tp := public.nz_demo_login('proctor','{}')->>'token';
    tp2 := public.nz_demo_login('proctor','{}')->>'token';
    o := public.nz_session_open(tp, null, 'فحص 31', 'قاعة 31', 60); sid := coalesce((o->>'id')::uuid, (o->'session'->>'id')::uuid);
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty) values (inst,'student','8031001','طالب 31','كلية 31') returning id into st;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty) values (inst,'student','8031002','طالب 31ب','كلية 31') returning id into st2;
    insert into nazaha.session_students(session_id, account_id, device_id, seat, ble_id, state, screen_on, last_heartbeat_at, locked)
      values (sid, st, null, 'B1', 32001, 'checked_in', false, now() - interval '10 minutes', true),
             (sid, st2, (nazaha.issue_login(st2, '{}')->'device'->>'id')::uuid, 'B2', 32002, 'checked_in', false, now() - interval '20 seconds', true);
    perform public.nz_session_start(tp, sid);
    select * into s from nazaha.sessions where id = sid;
    select * into ss from nazaha.session_students where session_id = sid and account_id = st;
    if nazaha.student_status(ss, s) <> 'asleep_check' then raise exception 'T1 FAIL %', nazaha.student_status(ss, s); end if;
    select * into ss from nazaha.session_students where session_id = sid and account_id = st2;
    if nazaha.student_status(ss, s) <> 'asleep' then raise exception 'T2 FAIL %', nazaha.student_status(ss, s); end if;
    update nazaha.session_students set excused = true, excused_at = now() where session_id = sid and account_id = st;
    select * into ss from nazaha.session_students where session_id = sid and account_id = st;
    if nazaha.student_status(ss, s) <> 'asleep' then raise exception 'T3 FAIL'; end if;
    -- no_device from another hall is refused
    o := public.nz_session_open(tp2, null, 'قاعة ثانية', 'قاعة 32', 60); sid2 := coalesce((o->>'id')::uuid, (o->'session'->>'id')::uuid);
    begin perform public.nz_mark_no_device(tp2, sid2, '8031001'); raise exception 'T4 FAIL';
    exception when others then if sqlerrm <> 'NZ_IN_OTHER_SESSION' then raise exception 'T4 FAIL %', sqlerrm; end if; end;
    -- medical note: flag only
    insert into nazaha.medical_exceptions(account_id, note) values (st2, 'سماعة طبية');
    r := public.nz_session_state(tp, sid);
    if exists (select 1 from jsonb_array_elements(r->'students') e where e ? 'medical_note') then raise exception 'T5 FAIL note leaked'; end if;
    if not exists (select 1 from jsonb_array_elements(r->'students') e where (e->>'has_medical')::boolean) then raise exception 'T5b FAIL'; end if;
    if public.nz_medical_note(tp, sid, st2)->>'note' <> 'سماعة طبية' then raise exception 'T6 FAIL'; end if;
    begin perform public.nz_medical_note(tp2, sid, st2); raise exception 'T6b FAIL'; exception when others then if sqlerrm not in ('NZ_FORBIDDEN','NZ_NOT_FOUND') then raise exception 'T6b FAIL %', sqlerrm; end if; end;
    -- Admin session without OTP (as after Microsoft): panel demands OTP, proctor calls still work
    insert into nazaha.accounts(institution_id, role, full_name, email) values (inst,'admin','مدير 31','adm31@x.jo') returning id into adm;
    insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (adm, extensions.gen_random_bytes(20), true, 0);
    ta := nazaha.issue_login(adm,'{}')->>'token';
    begin perform public.nz_admin_overview(ta); raise exception 'T7 FAIL'; exception when others then if sqlerrm <> 'NZ_OTP_REQUIRED' then raise exception 'T7 FAIL %', sqlerrm; end if; end;
    if (public.nz_verify_otp(ta, '000000')->>'error') <> 'NZ_BAD_OTP' then raise exception 'T8 FAIL'; end if;
    update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(ta);
    perform public.nz_admin_overview(ta);
    -- demo admin still signs in
    tok := public.nz_demo_admin_login('{}')->>'token';
    perform public.nz_admin_report(tok, (now() at time zone 'Asia/Amman')::date, (now() at time zone 'Asia/Amman')::date);
    -- owner is bound to the first oid
    insert into nazaha.institutions(code, name, email_domain, ms_tenant_ids) values ('own31', 'جامعة المالك', 'own31.test', array[own_ten]);
    insert into nazaha.platform_owners(email, full_name) values ('owner@own31.test', 'مالك');
    ow := public.nz_owner_issue('owner@own31.test', 'web', own_ten, '11111111-1111-1111-1111-111111111111')->>'owner_token';
    if ow is null then raise exception 'T9 FAIL'; end if;
    begin perform public.nz_owner_issue('owner@own31.test', 'web', own_ten, '22222222-2222-2222-2222-222222222222'); raise exception 'T10 FAIL';
    exception when others then if sqlerrm <> 'NZ_NOT_OWNER' then raise exception 'T10 FAIL %', sqlerrm; end if; end;
    -- tenant id is reserved to one institution
    begin perform public.nz_owner_create_institution(ow, 'dup31', 'جامعة مكررة', 'dup.edu.jo', own_ten); raise exception 'T11 FAIL';
    exception when others then if sqlerrm <> 'NZ_TENANT_TAKEN' then raise exception 'T11 FAIL %', sqlerrm; end if; end;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $t$;
