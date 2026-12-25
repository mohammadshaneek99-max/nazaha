-- A student reads what was recorded against him, and only against him. Everything is rolled back.
do $t$
declare
  i uuid; i2 uuid; ad uuid; pr uuid; pr2 uuid; ta text; tp text; tp2 text;
  a uuid; b uuid; n uuid; k uuid; o uuid; ta_s text; tb text; tn text; tk text; t_o text;
  s uuid; s2 uuid; r jsonb; x jsonb; v_seen timestamptz := now() - interval '40 seconds';
  v_events bigint; failed boolean; f pg_proc;
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('zz50', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz50b', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz50.test') returning id into ad;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true);
    ta := nazaha.issue_login(ad, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id = ad;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz50.test') returning id into pr;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'proctor', 'مراقب ثاني', 'p@zz50b.test') returning id into pr2;
    tp := nazaha.issue_login(pr, '{}')->>'token'; tp2 := nazaha.issue_login(pr2, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5001', 'طالب أ') returning id into a;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5002', 'طالب ب') returning id into b;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5003', 'طالب بلا ملاحظة') returning id into n;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5004', 'طالب سليم') returning id into k;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i2, 'student', '5001', 'طالب جامعة ثانية') returning id into o;

    s := (public.nz_session_open(tp, null, 'مادة', 'قاعة', 60)->>'id')::uuid;
    s2 := (public.nz_session_open(tp2, null, 'مادة ثانية', 'قاعة', 60)->>'id')::uuid;
    r := nazaha.issue_login(a, '{"platform":"ios"}'); ta_s := r->>'token';
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), (r->'device'->>'id')::uuid, null);
    r := nazaha.issue_login(b, '{"platform":"ios"}'); tb := r->>'token';
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), (r->'device'->>'id')::uuid, null);
    r := nazaha.issue_login(n, '{"platform":"ios"}'); tn := r->>'token';
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), (r->'device'->>'id')::uuid, null);
    r := nazaha.issue_login(k, '{"platform":"ios"}'); tk := r->>'token';
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), (r->'device'->>'id')::uuid, null);
    r := nazaha.issue_login(o, '{"platform":"ios"}'); t_o := r->>'token';
    perform nazaha.do_checkin(nazaha.auth(tp2, array['proctor']), (select q from nazaha.sessions q where id = s2), (r->'device'->>'id')::uuid, null);
    perform public.nz_session_start(tp, s);
    perform public.nz_session_start(tp2, s2);
    -- The exam began a minute ago, so the phones' reports below fall inside it.
    update nazaha.sessions set started_at = now() - interval '1 minute' where id in (s, s2);
    update nazaha.session_students set checked_in_at = now() - interval '2 minutes' where session_id in (s, s2);

    perform public.nz_student_event(ta_s, 'screen_opened', '{}', 80, v_seen);
    perform public.nz_decide(tp, s, a, 'violation', 'ملاحظة عن الطالب أ');
    perform public.nz_student_event(tb, 'exit_attempt', '{}', 70, v_seen);
    perform public.nz_decide(tp, s, b, 'violation', 'ملاحظة عن الطالب ب');
    perform public.nz_decide(tp, s, n, 'violation', '   ');
    perform public.nz_student_event(t_o, 'exit_attempt', '{}', 60, v_seen);
    perform public.nz_decide(tp2, s2, o, 'violation', 'ملاحظة جامعة ثانية');

    -- Reading the record writes nothing to the timeline.
    select count(*) into v_events from nazaha.events where session_id in (s, s2);
    r := public.nz_student_record(ta_s);
    if (select count(*) from nazaha.events where session_id in (s, s2)) <> v_events then raise exception 'reading wrote events'; end if;

    -- His own exam: the alert, when the phone reported it, when it was decided, and the note.
    if jsonb_array_length(r) <> 1 or (r->0->>'session_id')::uuid <> s then raise exception 'own record: %', r; end if;
    x := r->0->'recorded';
    if x->>'reason' is distinct from 'screen_opened' or x->>'note' is distinct from 'ملاحظة عن الطالب أ' then raise exception 'recorded: %', x; end if;
    if (x->>'at')::timestamptz is distinct from v_seen then raise exception 'time of the report: %', x; end if;
    if (x->>'decided_at')::timestamptz >= v_seen is not true then raise exception 'decided before reported: %', x; end if;
    if (r->0->>'violation')::boolean is not true then raise exception 'violation flag lost'; end if;
    -- Nothing of the student beside him, nor of another university.
    if r::text like '%الطالب ب%' or r::text like '%exit_attempt%' or r::text like '%جامعة ثانية%' then raise exception 'leak: %', r; end if;
    if r::text like '%' || b || '%' or r::text like '%' || pr || '%' then raise exception 'leaks an account id: %', r; end if;

    r := public.nz_student_record(tb);
    if jsonb_array_length(r) <> 1 or r->0->'recorded'->>'reason' is distinct from 'exit_attempt'
       or r->0->'recorded'->>'note' is distinct from 'ملاحظة عن الطالب ب'
       or r::text like '%الطالب أ%' or r::text like '%screen_opened%' then raise exception 'second student: %', r; end if;

    -- A blank note is no note; an alert without a report from the phone carries the decision time.
    x := public.nz_student_record(tn)->0->'recorded';
    if x is null or jsonb_typeof(x->'note') is distinct from 'null' or x->>'at' is distinct from x->>'decided_at' then raise exception 'no note: %', x; end if;

    -- No violation: nothing recorded, and none of the others' entries.
    r := public.nz_student_record(tk);
    if jsonb_array_length(r) <> 1 or jsonb_typeof(r->0->'recorded') is distinct from 'null' or r::text like '%ملاحظة%' then raise exception 'clean student: %', r; end if;

    -- Same university number at another university: only that university's exam.
    r := public.nz_student_record(t_o);
    if jsonb_array_length(r) <> 1 or (r->0->>'session_id')::uuid <> s2 or r->0->'recorded'->>'note' is distinct from 'ملاحظة جامعة ثانية'
       or r::text like '%الطالب%' then raise exception 'other university: %', r; end if;

    -- A proctor or an admin cannot read it at all, and neither can a made-up token.
    failed := false;
    begin perform public.nz_student_record(tp); exception when others then failed := true; end;
    if not failed then raise exception 'proctor reads a student record'; end if;
    failed := false;
    begin perform public.nz_student_record(ta); exception when others then failed := true; end;
    if not failed then raise exception 'admin reads a student record'; end if;
    failed := false;
    begin perform public.nz_student_record(repeat('0', 64)); exception when others then failed := true; end;
    if not failed then raise exception 'unknown token accepted'; end if;

    -- A violation the proctor takes back leaves nothing to show.
    perform public.nz_decide(tp, s, n, 'clear_violation');
    if jsonb_typeof(public.nz_student_record(tn)->0->'recorded') is distinct from 'null' then raise exception 'cleared violation still shown'; end if;

    -- After an accepted objection the violation is gone, and what it was about can still be read.
    perform public.nz_session_end(tp, s);
    r := public.nz_student_record(ta_s);
    if (r->0->>'can_appeal')::boolean is not true then raise exception 'cannot appeal: %', r; end if;
    perform public.nz_student_appeal(ta_s, s, 'الشاشة أضاءت من إشعار ولم ألمس الجوال');
    perform public.nz_admin_decide_appeal(ta, (select id from nazaha.appeals where session_id = s and account_id = a), true, 'قُبل');
    r := public.nz_student_record(ta_s);
    if (r->0->>'violation')::boolean or r->0->'appeal'->>'status' is distinct from 'accepted'
       or r->0->'recorded'->>'reason' is distinct from 'screen_opened' then
      raise exception 'after the objection: %', r;
    end if;

    -- Still closed to direct reads, and still callable by the app.
    select * into f from pg_proc where oid = 'public.nz_student_record(text)'::regprocedure;
    if not f.prosecdef or f.proconfig is distinct from array['search_path=""'] then raise exception 'function settings: %', f.proconfig; end if;
    if not has_function_privilege('anon', 'public.nz_student_record(text)', 'execute') then raise exception 'app cannot call it'; end if;
    if has_table_privilege('anon', 'nazaha.events', 'select') or has_schema_privilege('anon', 'nazaha', 'usage') then raise exception 'schema open'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
