-- Panel lists, staff import and the admin-actions log: role checks, university and faculty isolation,
-- search spelling, and the student-to-staff question. Everything is rolled back.
do $t$
declare i uuid; i2 uuid; ad uuid; ad2 uuid; dn uuid; pr uuid; st uuid; st2 uuid; st3 uuid; st4 uuid; x2 uuid;
  ta text; ta2 text; td text; tp text; ts text; d1 uuid; d3 uuid; s1 uuid; s2 uuid; e1 uuid; e2 uuid;
  r jsonb; e jsonb; q text; failed boolean; msg text; det text;
begin
  begin
    insert into nazaha.institutions(code, name, login_method, email_domain) values ('zz48', 'جامعة فحص', 'microsoft', 'zz48.test') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz48b', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz48.test') returning id into ad;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'admin', 'مدير ثاني', 'a@zz48b.test') returning id into ad2;
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (i, 'dean', 'عميد', 'd@zz48.test', 'كلية الهندسة') returning id into dn;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true), (ad2, '\x00', true), (dn, '\x00', true);
    ta := nazaha.issue_login(ad, '{"platform":"web"}')->>'token'; ta2 := nazaha.issue_login(ad2, '{}')->>'token'; td := nazaha.issue_login(dn, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id in (ad, ad2, dn);
    insert into nazaha.accounts(institution_id, role, full_name, email, university_number) values (i, 'proctor', 'مراقب أول', 'p@zz48.test', 'E77') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email) values
      (i, 'student', '4801001', 'أحمد علي العُمري', 'كلية الهندسة', 'ahmad@zz48.test') returning id into st;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email) values
      (i, 'student', '4801002', 'فاطمة إبراهيم مصطفى', 'كلية الآداب', 'fatima@zz48.test') returning id into st2;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email) values
      (i, 'student', '4801003', 'سارة يحيى', 'كلية الآداب', 'sara@zz48.test') returning id into st3;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email) values
      (i, 'student', '4801004', 'ليث حسن', 'كلية الهندسة', 'laith@zz48.test') returning id into st4;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, email) values
      (i2, 'student', '4801001', 'أحمد من جامعة ثانية', 'كلية الهندسة', 'other@zz48b.test') returning id into x2;
    r := nazaha.issue_login(st, '{"platform":"ios"}'); ts := r->>'token'; d1 := (r->'device'->>'id')::uuid;
    d3 := (nazaha.issue_login(st3, '{"platform":"android"}')->'device'->>'id')::uuid;

    -- Two ended sessions: one with an engineering student and a violation, one with arts students only.
    s1 := (public.nz_session_open(tp, null, 'رياضيات هندسية', 'مدرج الهندسة 1', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s1), d1, null);
    perform public.nz_session_start(tp, s1);
    perform public.nz_student_event(ts, 'exit_attempt');
    perform public.nz_decide(tp, s1, st, 'violation');
    perform public.nz_session_end(tp, s1);
    s2 := (public.nz_session_open(tp, null, 'أدب عربي', 'قاعة 5', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s2), d3, null);
    perform public.nz_session_start(tp, s2);
    perform public.nz_session_end(tp, s2);

    -- Only admins and faculty deans get in; a proctor or a student token is refused everywhere.
    foreach q in array array[
      $$select public.nz_admin_institution(%L)$$, $$select public.nz_admin_find_students(%L)$$,
      $$select public.nz_admin_find_sessions(%L, null, null)$$, $$select public.nz_admin_find_exams(%L)$$,
      $$select public.nz_admin_exam_conflicts(%L, null, 'قاعة', now(), 60)$$, $$select public.nz_admin_actions(%L)$$,
      $$select public.nz_admin_import_staff(%L, '[]')$$,
      $$select public.nz_admin_upsert_staff(%L, null, 'اسم', 'new@zz48.test', null)$$] loop
      foreach msg in array array[tp, ts, repeat('0', 64)] loop
        failed := false;
        begin execute format(q, msg); exception when others then failed := sqlerrm in ('NZ_FORBIDDEN', 'NZ_AUTH'); end;
        if not failed then raise exception 'not refused: %', q; end if;
      end loop;
    end loop;
    -- A dean reads sessions, the actions log and his university's settings, and nothing else here.
    foreach q in array array[
      $$select public.nz_admin_find_students(%L)$$, $$select public.nz_admin_find_exams(%L)$$,
      $$select public.nz_admin_exam_conflicts(%L, null, 'قاعة', now(), 60)$$, $$select public.nz_admin_import_staff(%L, '[]')$$,
      $$select public.nz_admin_upsert_staff(%L, null, 'اسم', 'new@zz48.test', null)$$] loop
      failed := false;
      begin execute format(q, td); exception when others then failed := sqlerrm = 'NZ_FORBIDDEN'; end;
      if not failed then raise exception 'dean not refused: %', q; end if;
    end loop;
    if has_function_privilege('anon', 'nazaha.plain_text(text)', 'execute') or has_function_privilege('anon', 'nazaha.search_words(text)', 'execute') then
      raise exception 'helpers open to clients';
    end if;
    if not has_function_privilege('anon', 'public.nz_admin_upsert_staff(text,uuid,text,text,text,text,boolean,text,text,boolean)', 'execute') then
      raise exception 'staff save not granted';
    end if;

    -- Institution: sign-in method, faculties with counts; the dean gets his faculty only and no domains.
    r := public.nz_admin_institution(ta);
    if (r->>'uses_codes')::boolean or r->'email_domains' <> '["zz48.test"]' or jsonb_array_length(r->'faculties') <> 2 then raise exception 'institution: %', r; end if;
    if not exists (select 1 from jsonb_array_elements(r->'faculties') f where f->>'name' = 'كلية الآداب' and (f->>'students')::int = 2) then raise exception 'faculty counts: %', r; end if;
    r := public.nz_admin_institution(td);
    if r->'faculties' <> '[{"name":"كلية الهندسة","students":2}]' or r->'email_domains' <> 'null' then raise exception 'dean institution: %', r; end if;
    if not (public.nz_admin_institution(ta2)->>'uses_codes')::boolean or jsonb_array_length(public.nz_admin_institution(ta2)->'faculties') <> 1 then raise exception 'other institution'; end if;

    -- Student search: every spelling of the same name, each word on its own, digits, email, faculty.
    r := public.nz_admin_find_students(ta);
    if (r->>'total')::int <> 4 or jsonb_array_length(r->'rows') <> 4 or r->'rows'->0->>'university_number' <> '4801001' then raise exception 'all students: %', r; end if;
    foreach q in array array['احمد', 'أحمد', 'العمري احمد', 'عمري علي', '٤٨٠١٠٠١', '01001', 'AHMAD@zz48', 'الهندسه احمد'] loop
      r := public.nz_admin_find_students(ta, q);
      if (r->>'total')::int <> 1 or r->'rows'->0->>'id' <> st::text then raise exception 'search "%": %', q, r; end if;
    end loop;
    if (public.nz_admin_find_students(ta, 'فاطمه ابراهيم مصطفي')->>'total')::int <> 1 then raise exception 'ta marbuta / alef maqsura'; end if;
    if (public.nz_admin_find_students(ta, 'احمد سارة')->>'total')::int <> 0 then raise exception 'words must all match'; end if;
    if (public.nz_admin_find_students(ta, '%')->>'total')::int <> 0 or (public.nz_admin_find_students(ta, '_')->>'total')::int <> 0 then raise exception 'wildcards leak'; end if;
    r := public.nz_admin_find_students(ta, null, 'كلية الآداب');
    if (r->>'total')::int <> 2 then raise exception 'faculty filter: %', r; end if;
    -- Paging keeps the total.
    r := public.nz_admin_find_students(ta, null, null, null, 2, 2);
    if (r->>'total')::int <> 4 or jsonb_array_length(r->'rows') <> 2 or r->'rows'->0->>'university_number' <> '4801003' then raise exception 'paging: %', r; end if;
    -- Signed in means a phone was ever registered, at a Microsoft university too (no password exists there).
    r := public.nz_admin_find_students(ta, null, null, 'signed_in');
    if (r->>'total')::int <> 2 or not (r->'rows'->0->>'signed_in')::boolean or (r->'rows'->0->>'activated')::boolean then raise exception 'signed in: %', r; end if;
    update nazaha.devices set revoked_at = now() where id = d3;
    r := public.nz_admin_find_students(ta, null, null, 'not_signed_in');
    if (r->>'total')::int <> 2 or (select array_agg(x->>'university_number' order by 1) from jsonb_array_elements(r->'rows') x) <> array['4801002','4801004'] then raise exception 'not signed in: %', r; end if;
    r := public.nz_admin_find_students(ta, null, 'كلية الهندسة', 'not_signed_in');
    if (r->>'total')::int <> 1 or r->'rows'->0->>'university_number' <> '4801004' then raise exception 'state and faculty: %', r; end if;
    failed := false;
    begin perform public.nz_admin_find_students(ta, null, null, 'anything'); exception when others then failed := sqlerrm = 'NZ_BAD_INPUT'; end;
    if not failed then raise exception 'bad state accepted'; end if;
    -- The other university sees its own student of the same number and nothing else.
    r := public.nz_admin_find_students(ta2, '4801001');
    if (r->>'total')::int <> 1 or r->'rows'->0->>'id' <> x2::text then raise exception 'students cross university: %', r; end if;
    if (public.nz_admin_find_students(ta2, 'العمري')->>'total')::int <> 0 then raise exception 'students leak'; end if;

    -- The profile names each device.
    if public.nz_admin_student_profile(ta, st)->'devices'->0->>'id' <> d1::text then raise exception 'profile device id'; end if;

    -- Sessions: total, search, violations only, paging.
    r := public.nz_admin_find_sessions(ta, null, null);
    if (r->>'total')::int <> 2 or jsonb_array_length(r->'rows') <> 2 then raise exception 'sessions: %', r; end if;
    r := public.nz_admin_find_sessions(ta, null, null, 'الهندسه رياضيات');
    if (r->>'total')::int <> 1 or r->'rows'->0->>'id' <> s1::text or (r->'rows'->0->>'violations')::int <> 1 or r->'rows'->0->>'proctor' <> 'مراقب أول' then raise exception 'sessions search: %', r; end if;
    if (public.nz_admin_find_sessions(ta, null, null, 'مراقب اول')->>'total')::int <> 2 then raise exception 'sessions by proctor'; end if;
    r := public.nz_admin_find_sessions(ta, null, null, null, true);
    if (r->>'total')::int <> 1 or r->'rows'->0->>'id' <> s1::text then raise exception 'violations only: %', r; end if;
    r := public.nz_admin_find_sessions(ta, null, null, null, false, 1, 1);
    if (r->>'total')::int <> 2 or jsonb_array_length(r->'rows') <> 1
       or r->'rows'->0->>'id' = public.nz_admin_find_sessions(ta, null, null, null, false, 1, 0)->'rows'->0->>'id' then raise exception 'sessions paging: %', r; end if;
    if (public.nz_admin_find_sessions(ta, (now() at time zone 'Asia/Amman')::date - 40, (now() at time zone 'Asia/Amman')::date - 10)->>'total')::int <> 0 then raise exception 'sessions range'; end if;
    failed := false;
    begin perform public.nz_admin_find_sessions(ta, (now() at time zone 'Asia/Amman')::date - 400, (now() at time zone 'Asia/Amman')::date); exception when others then failed := sqlerrm = 'NZ_BAD_RANGE'; end;
    if not failed then raise exception 'range over a year accepted'; end if;
    -- The engineering dean sees the engineering session with his students' numbers; the arts one is not his.
    r := public.nz_admin_find_sessions(td, null, null);
    if (r->>'total')::int <> 1 or r->'rows'->0->>'id' <> s1::text or (r->'rows'->0->>'students')::int <> 1 then raise exception 'dean sessions: %', r; end if;
    if (public.nz_admin_find_sessions(td, null, null, 'ادب')->>'total')::int <> 0 then raise exception 'dean finds another faculty'; end if;
    if (public.nz_admin_find_sessions(ta2, null, null)->>'total')::int <> 0 then raise exception 'sessions leak'; end if;

    -- Exams: today onward unless a day is given; a clash and a near-duplicate hall are reported.
    e1 := (public.nz_admin_upsert_exam(ta, null, 'فيزياء', 'PHY101', 'مدرج الهندسة 1', now() + interval '2 days', 90, pr)->>'id')::uuid;
    e2 := (public.nz_admin_upsert_exam(ta, null, 'تاريخ قديم', null, 'قاعة 5', now() - interval '45 days', 60, null)->>'id')::uuid;
    perform public.nz_admin_upsert_exam(ta2, null, 'فيزياء ثانية', null, 'مدرج الهندسة 1', now() + interval '2 days', 90, null);
    r := public.nz_admin_find_exams(ta);
    if (r->>'total')::int <> 1 or r->'rows'->0->>'id' <> e1::text or r->'rows'->0->>'proctor_name' <> 'مراقب أول' then raise exception 'exams default: %', r; end if;
    r := public.nz_admin_find_exams(ta, (now() at time zone 'Asia/Amman')::date - 60);
    if (r->>'total')::int <> 2 or r->'rows'->0->>'id' <> e2::text then raise exception 'exams from a day: %', r; end if;
    if (public.nz_admin_find_exams(ta, (now() at time zone 'Asia/Amman')::date - 60, (now() at time zone 'Asia/Amman')::date - 30)->>'total')::int <> 1 then raise exception 'exams to a day'; end if;
    if (public.nz_admin_find_exams(ta, null, null, 'phy101 الهندسه')->>'total')::int <> 1 or (public.nz_admin_find_exams(ta, null, null, 'كيمياء')->>'total')::int <> 0 then raise exception 'exams search'; end if;
    r := public.nz_admin_exam_conflicts(ta, null, 'مدرج الهندسه 1', now() + interval '2 days 1 hour', 60);
    if jsonb_array_length(r->'clashes') <> 1 or r->'clashes'->0->>'id' <> e1::text or r->'similar_halls' <> '["مدرج الهندسة 1"]' then raise exception 'conflicts: %', r; end if;
    r := public.nz_admin_exam_conflicts(ta, e1, 'مدرج الهندسة 1', now() + interval '2 days', 90);
    if r <> '{"clashes":[],"similar_halls":[]}' then raise exception 'exam clashes with itself: %', r; end if;
    if jsonb_array_length(public.nz_admin_exam_conflicts(ta, null, 'مدرج الهندسة 1', now() + interval '2 days 90 minutes', 60)->'clashes') <> 0 then raise exception 'back-to-back counted as a clash'; end if;
    if jsonb_array_length(public.nz_admin_exam_conflicts(ta, null, 'قاعة 9', now() + interval '2 days', 60)->'clashes') <> 0 then raise exception 'other hall clashes'; end if;
    -- The other university has an exam in a hall of the same name at the same time: it sees only its own.
    r := public.nz_admin_exam_conflicts(ta2, null, 'مدرج الهندسة 1', now() + interval '2 days', 60);
    if jsonb_array_length(r->'clashes') <> 1 or r->'clashes'->0->>'course_name' <> 'فيزياء ثانية' then raise exception 'conflicts cross university: %', r; end if;
    if (public.nz_admin_find_exams(ta2)->>'total')::int <> 1 then raise exception 'exams leak'; end if;

    -- A student's email in the staff form: the server names him and changes nothing until told to.
    failed := false;
    begin perform public.nz_admin_upsert_staff(ta, null, 'ليث مراقب', 'LAITH@zz48.test', null, 'proctor');
    exception when others then get stacked diagnostics msg = message_text, det = pg_exception_detail; failed := true; end;
    if not failed or msg <> 'NZ_EMAIL_IS_STUDENT' or det <> 'ليث حسن · 4801004' then raise exception 'student email: % / %', msg, det; end if;
    if (select role from nazaha.accounts where id = st4) <> 'student' then raise exception 'student converted without asking'; end if;
    -- A student with an exam on record is never converted, asked or not.
    failed := false;
    begin perform public.nz_admin_upsert_staff(ta, null, 'أحمد', 'ahmad@zz48.test', null, 'proctor', true, null, null, true); exception when others then failed := sqlerrm = 'NZ_EMAIL_TAKEN'; end;
    if not failed or (select role from nazaha.accounts where id = st) <> 'student' then raise exception 'student with a record converted'; end if;
    r := public.nz_admin_upsert_staff(ta, null, 'ليث مراقب', 'laith@zz48.test', null, 'proctor', true, null, null, true);
    if r->>'id' <> st4::text or (select role from nazaha.accounts where id = st4) <> 'proctor' then raise exception 'confirmed conversion'; end if;
    if not exists (select 1 from nazaha.events where account_id = st4 and type = 'staff_saved' and (detail->>'was_student')::boolean) then raise exception 'conversion not logged'; end if;
    -- The other university's admin cannot reach this account by the same email.
    r := public.nz_admin_upsert_staff(ta2, null, 'ليث آخر', 'laith@zz48.test', null, 'proctor');
    if r->>'id' = st4::text or (select institution_id from nazaha.accounts where id = (r->>'id')::uuid) <> i2 then raise exception 'staff cross university'; end if;

    -- The student import reports the number it did not write because a staff account holds it.
    r := public.nz_admin_import_students(ta, '[{"number":"E77","name":"طالب برقم مراقب"},{"number":"4801009","name":"طالب جديد","faculty":"كلية الآداب"}]');
    if (r->>'new')::int <> 1 or r->'skipped' <> '["E77"]' or (select role from nazaha.accounts where id = pr) <> 'proctor' then raise exception 'import skipped: %', r; end if;

    -- Staff import: new and updated rows are written, everything else is skipped with its reason.
    r := public.nz_admin_import_staff(ta, jsonb_build_array(
      jsonb_build_object('name', 'د. منى', 'email', 'Mona@zz48.test', 'number', 'E10'),
      jsonb_build_object('name', 'د. رامي', 'email', 'rami@zz48.test', 'role', 'dean', 'faculty', 'كلية الآداب'),
      jsonb_build_object('name', 'مراقب أول محدّث', 'email', 'p@zz48.test', 'role', 'dean', 'faculty', 'كلية الآداب'),
      jsonb_build_object('name', 'مدير جديد', 'email', 'boss@zz48.test', 'role', 'admin'),
      jsonb_build_object('name', 'عميد بلا كلية', 'email', 'nofac@zz48.test', 'role', 'dean'),
      jsonb_build_object('name', 'دور غريب', 'email', 'odd@zz48.test', 'role', 'owner'),
      jsonb_build_object('name', 'فاطمة', 'email', 'fatima@zz48.test'),
      jsonb_build_object('name', 'بلا بريد'),
      jsonb_build_object('name', 'رقم مأخوذ', 'email', 'taken@zz48.test', 'number', '4801002')));
    if (r->>'new')::int <> 2 or (r->>'updated')::int <> 1 then raise exception 'staff import counts: %', r; end if;
    if (select array_agg(x->>'why' order by x->>'why') from jsonb_array_elements(r->'skipped') x)
       <> array['admin_role','bad_role','incomplete','no_faculty','number_taken','student'] then raise exception 'staff import skipped: %', r->'skipped'; end if;
    if not exists (select 1 from nazaha.accounts where institution_id = i and email = 'mona@zz48.test' and role = 'proctor' and university_number = 'E10' and password_hash is null and active) then raise exception 'imported proctor'; end if;
    if not exists (select 1 from nazaha.accounts where institution_id = i and email = 'rami@zz48.test' and role = 'dean' and faculty = 'كلية الآداب') then raise exception 'imported dean'; end if;
    -- An existing account keeps its role; only the name changed.
    if (select role || ':' || full_name || ':' || coalesce(faculty, '-') from nazaha.accounts where id = pr) <> 'proctor:مراقب أول محدّث:-' then raise exception 'import changed a role'; end if;
    if exists (select 1 from nazaha.accounts where institution_id = i and email in ('boss@zz48.test', 'nofac@zz48.test', 'odd@zz48.test', 'taken@zz48.test')) then raise exception 'skipped row written'; end if;
    if (select role from nazaha.accounts where id = st2) <> 'student' or (select count(*) from nazaha.accounts where institution_id = i and role = 'admin') <> 1 then raise exception 'import touched a student or made an admin'; end if;
    failed := false;
    begin perform public.nz_admin_import_staff(ta, '{}'); exception when others then failed := sqlerrm = 'NZ_BAD_INPUT'; end;
    if not failed then raise exception 'staff import accepts a non-list'; end if;
    -- The same email at the other university is a separate account.
    r := public.nz_admin_import_staff(ta2, '[{"name":"منى الثانية","email":"mona@zz48.test"}]');
    if (r->>'new')::int <> 1 or (select count(*) from nazaha.accounts where email = 'mona@zz48.test') <> 2 or (select full_name from nazaha.accounts where institution_id = i and email = 'mona@zz48.test') <> 'د. منى' then raise exception 'staff import cross university'; end if;

    -- Admin actions: what admins did, newest first; no exam events, no student sign-ins.
    perform public.nz_admin_set_student(ta, st, false, false);
    perform public.nz_admin_set_student(ta, st2, false, false);
    perform public.nz_admin_revoke_device(ta, d1);
    r := public.nz_admin_actions(ta);
    if (r->>'total')::int <> jsonb_array_length(r->'rows') then raise exception 'actions total'; end if;
    if (select array_agg(distinct x->>'type' order by x->>'type') from jsonb_array_elements(r->'rows') x)
       <> array['device_revoked','exam_saved','login','staff_imported','staff_saved','student_changed','students_imported'] then raise exception 'action types: %', r; end if;
    if r->'rows'->0->>'type' <> 'device_revoked' or r->'rows'->0->>'subject' <> 'أحمد علي العُمري' or r->'rows'->0->>'actor' <> 'مدير' or r->'rows'->0->'detail' ? 'device_id' then raise exception 'device action: %', r->'rows'->0; end if;
    select x into e from jsonb_array_elements(r->'rows') x where x->>'type' = 'login';
    if e->>'actor' <> 'مدير' or e->>'subject' is not null then raise exception 'panel sign-in row: %', e; end if;
    r := public.nz_admin_actions(ta, null, null, 2, 1);
    if jsonb_array_length(r->'rows') <> 2 or (r->>'total')::int < 6 then raise exception 'actions paging: %', r; end if;
    if (public.nz_admin_actions(ta, (now() at time zone 'Asia/Amman')::date - 40, (now() at time zone 'Asia/Amman')::date - 10)->>'total')::int <> 0 then raise exception 'actions range'; end if;
    -- The engineering dean: the two actions on his faculty's student, nothing on the arts student or on staff.
    r := public.nz_admin_actions(td);
    if (r->>'total')::int <> 2 or (select array_agg(x->>'type' order by x->>'type') from jsonb_array_elements(r->'rows') x) <> array['device_revoked','student_changed']
       or exists (select 1 from jsonb_array_elements(r->'rows') x where x->>'subject' <> 'أحمد علي العُمري') then raise exception 'dean actions: %', r; end if;
    -- The other university sees its own three saves only.
    r := public.nz_admin_actions(ta2);
    if (r->>'total')::int <> 3 or exists (select 1 from jsonb_array_elements(r->'rows') x where x->>'actor' <> 'مدير ثاني') then raise exception 'actions cross university: %', r; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
