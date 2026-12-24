-- A deleted student stays visible to the university, marked as deleted. Everything is rolled back.
do $t$
declare i uuid; i2 uuid; ad uuid; ad2 uuid; pr uuid; st uuid; s2 uuid; dn uuid; ta text; ta2 text; tp text; ts text; td text; d1 uuid; s uuid; r jsonb; e jsonb; failed boolean;
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('zz43', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz43b', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz43.test') returning id into ad;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'admin', 'مدير ثاني', 'a@zz43b.test') returning id into ad2;
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (i, 'dean', 'عميد', 'd@zz43.test', 'هندسة') returning id into dn;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true), (ad2, '\x00', true), (dn, '\x00', true);
    ta := nazaha.issue_login(ad, '{}')->>'token'; ta2 := nazaha.issue_login(ad2, '{}')->>'token'; td := nazaha.issue_login(dn, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id in (ad, ad2, dn);
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz43.test') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty) values (i, 'student', '4301', 'طالب يحذف', 'هندسة') returning id into st;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty) values (i, 'student', '4302', 'طالب باقي', 'هندسة') returning id into s2;
    r := nazaha.issue_login(st, '{"platform":"ios","model":"iPhone 15"}'); ts := r->>'token'; d1 := (r->'device'->>'id')::uuid;
    insert into nazaha.medical_exceptions(account_id, note, created_by) values (st, 'ملاحظة طبية', ad);

    -- An exam with a violation on the record, then the student deletes the account.
    s := (public.nz_session_open(tp, null, 'مادة', 'قاعة', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), d1, null);
    perform public.nz_session_start(tp, s);
    perform public.nz_student_event(ts, 'exit_attempt');
    perform public.nz_decide(tp, s, st, 'violation');
    perform public.nz_session_end(tp, s);
    perform public.nz_delete_account(ts);
    if (select deleted_at from nazaha.accounts where id = st) is null then raise exception 'not deleted'; end if;
    -- What the privacy policy promises is gone; the name, the number and the record are not.
    if exists (select 1 from nazaha.medical_exceptions where account_id = st) then raise exception 'medical note kept'; end if;
    if exists (select 1 from nazaha.devices where account_id = st and model is not null) then raise exception 'phone model kept'; end if;

    -- Students list: still there, marked, and found by search; the other student is not marked.
    r := public.nz_admin_list(ta, 'students', '4301');
    if jsonb_array_length(r) <> 1 or r->0->>'full_name' <> 'طالب يحذف' or r->0->>'deleted_at' is null then raise exception 'list: %', r; end if;
    r := public.nz_admin_list(ta, 'students', '4302');
    if jsonb_array_length(r) <> 1 or r->0->>'deleted_at' is not null then raise exception 'list marks a live student'; end if;

    -- Profile opens, marked, with the violation still on it.
    r := public.nz_admin_student_profile(ta, st);
    if r->'account'->>'deleted_at' is null or r->'account'->>'university_number' <> '4301' then raise exception 'profile account'; end if;
    if not exists (select 1 from jsonb_array_elements(r->'exams') x where (x->>'violation')::boolean) then raise exception 'violation lost'; end if;
    if public.nz_admin_student_profile(ta, s2)->'account'->>'deleted_at' is not null then raise exception 'profile marks a live student'; end if;
    -- The faculty dean sees the same.
    if public.nz_admin_student_profile(td, st)->'account'->>'deleted_at' is null then raise exception 'dean profile'; end if;

    -- Session record: the row is marked, for the admin and for the faculty dean.
    r := public.nz_admin_session_detail(ta, s);
    select q into e from jsonb_array_elements(r->'students') q where q->>'account_id' = st::text;
    if e is null or (e->>'deleted')::boolean is not true or e->>'full_name' <> 'طالب يحذف' or (e->>'violation')::boolean is not true then raise exception 'record: %', e; end if;
    r := public.nz_admin_session_detail(td, s);
    select q into e from jsonb_array_elements(r->'students') q where q->>'account_id' = st::text;
    if e is null or (e->>'deleted')::boolean is not true then raise exception 'dean record'; end if;

    -- Another university still sees nothing of this student.
    if jsonb_array_length(public.nz_admin_list(ta2, 'students', '4301')) <> 0 then raise exception 'other university list'; end if;
    failed := false;
    begin perform public.nz_admin_student_profile(ta2, st); exception when others then failed := true; end;
    if not failed then raise exception 'other university profile'; end if;

    -- Deleting still signs the student out everywhere.
    failed := false;
    begin perform public.nz_me(ts); exception when others then failed := true; end;
    if not failed then raise exception 'deleted student still signed in'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
