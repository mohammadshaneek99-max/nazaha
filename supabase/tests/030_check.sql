-- Student appeals and record verification codes. Needs the `demo` institution. Everything is rolled back.
do $t$
declare inst uuid; tp text; o jsonb; sid uuid; st1 uuid; st2 uuid; ts1 text; ts2 text; r jsonb; adm uuid; ta text; dn uuid; td text; dn2 uuid; td2 text; ap uuid; tdemo text; v_code text;
begin
  begin
    -- The trial sign-in follows its switch (042); the switch goes back with the rollback.
    insert into nazaha.app_config(key, value) values ('demo_button', '{"enabled": true}')
      on conflict (key) do update set value = excluded.value;
    select id into inst from nazaha.institutions where code='demo';
    tp := public.nz_demo_login('proctor','{}')->>'token';
    o := public.nz_session_open(tp, null, 'فحص الاعتراض', 'قاعة 9', 60); sid := coalesce((o->>'id')::uuid, (o->'session'->>'id')::uuid);
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty) values (inst,'student','8030001','طالب أول','كلية الفحص ٣٠') returning id into st1;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty) values (inst,'student','8030002','طالب ثاني','كلية الفحص ٣٠') returning id into st2;
    insert into nazaha.session_students(session_id, account_id, seat, ble_id) values (sid, st1, 'A1', 31001), (sid, st2, 'A2', 31002);
    perform public.nz_session_start(tp, sid);
    perform public.nz_decide(tp, sid, st1, 'violation', 'فحص');
    perform public.nz_session_end(tp, sid);
    ts1 := nazaha.issue_login(st1,'{}')->>'token'; ts2 := nazaha.issue_login(st2,'{}')->>'token';
    r := public.nz_student_record(ts1);
    if (r->0->>'can_appeal')::boolean is not true then raise exception 'T1 FAIL %', r; end if;
    begin perform public.nz_student_appeal(ts1, sid, 'قصير'); raise exception 'T2 FAIL'; exception when others then if sqlerrm <> 'NZ_BAD_INPUT' then raise exception 'T2 FAIL %', sqlerrm; end if; end;
    ap := (public.nz_student_appeal(ts1, sid, 'الجوال ضوّى من إشعار ما فتحته، والدكتور شافني')->>'id')::uuid;
    begin perform public.nz_student_appeal(ts1, sid, 'مرة ثانية نفس الاعتراض'); raise exception 'T3 FAIL'; exception when others then if sqlerrm <> 'NZ_APPEAL_EXISTS' then raise exception 'T3 FAIL %', sqlerrm; end if; end;
    begin perform public.nz_student_appeal(ts2, sid, 'ما عندي مخالفة بس بجرب'); raise exception 'T4 FAIL'; exception when others then if sqlerrm <> 'NZ_NO_VIOLATION' then raise exception 'T4 FAIL %', sqlerrm; end if; end;
    -- Students cannot list appeals.
    begin perform public.nz_admin_appeals(ts1); raise exception 'T5 FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T5 FAIL %', sqlerrm; end if; end;
    -- A dean of another faculty can neither see nor decide.
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (inst,'dean','عميد ثاني','d2-030@x.jo','كلية أخرى') returning id into dn2;
    insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (dn2, extensions.gen_random_bytes(20), true, 0);
    td2 := nazaha.issue_login(dn2,'{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id = dn2;
    if jsonb_array_length(public.nz_admin_appeals(td2)) <> 0 then raise exception 'T6 FAIL'; end if;
    begin perform public.nz_admin_decide_appeal(td2, ap, true); raise exception 'T6b FAIL'; exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise exception 'T6b FAIL %', sqlerrm; end if; end;
    -- Demo admin cannot decide.
    tdemo := public.nz_demo_admin_login('{}')->>'token';
    begin perform public.nz_admin_decide_appeal(tdemo, ap, true); raise exception 'T7 FAIL'; exception when others then if sqlerrm <> 'NZ_DEMO_READONLY' then raise exception 'T7 FAIL %', sqlerrm; end if; end;
    -- Same-faculty dean can see and accept.
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (inst,'dean','عميد الفحص','d1-030@x.jo','كلية الفحص ٣٠') returning id into dn;
    insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (dn, extensions.gen_random_bytes(20), true, 0);
    td := nazaha.issue_login(dn,'{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id = dn;
    r := public.nz_admin_appeals(td);
    if jsonb_array_length(r) <> 1 or jsonb_array_length(r->0->'events') < 1 then raise exception 'T8 FAIL %', r; end if;
    perform public.nz_admin_decide_appeal(td, ap, true, 'العذر مقبول');
    if (select violation from nazaha.session_students where session_id = sid and account_id = st1) then raise exception 'T9 FAIL'; end if;
    begin perform public.nz_admin_decide_appeal(td, ap, false); raise exception 'T10 FAIL'; exception when others then if sqlerrm <> 'NZ_APPEAL_DECIDED' then raise exception 'T10 FAIL %', sqlerrm; end if; end;
    if public.nz_student_record(ts1)->0->'appeal'->>'status' <> 'accepted' then raise exception 'T11 FAIL'; end if;
    -- Verification code
    select verify_code into v_code from nazaha.sessions where id = sid;
    r := public.nz_verify_record(lower(v_code));
    if (r->>'valid')::boolean is not true or (r->>'violations')::int <> 0 or (r->>'students')::int <> 2 or r ? 'student' then raise exception 'T12 FAIL %', r; end if;
    if (public.nz_verify_record('000000000000')->>'valid')::boolean then raise exception 'T13 FAIL'; end if;
    if public.nz_admin_session_detail(td, sid)->'meta'->>'verify_code' <> v_code then raise exception 'T14 FAIL'; end if;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $t$;
