-- One university for the panel checks: staff, two students, an ended exam with violations and appeals,
-- a running exam and a platform owner. Leaves the signed-in sessions in the temporary table `seeded`.
do $$
declare
  inst uuid; admin uuid; proctor uuid; student uuid; student2 uuid; device uuid; device2 uuid;
  ended uuid; running uuid; login jsonb;
  admin_token text; proctor_token text; student_token text; student2_token text; owner_token text;
  tenant constant text := '11111111-1111-1111-1111-111111111111';
begin
  insert into nazaha.institutions(code, name, login_method, email_domain, ms_tenant_ids)
  values ('pb', 'جامعة الفحص', 'password', 'pb.test', array[tenant]) returning id into inst;

  insert into nazaha.accounts(institution_id, role, full_name, email)
  values (inst, 'admin', 'المدير الأول', 'a1@pb.test') returning id into admin;
  insert into nazaha.admin_totp(account_id, secret, enabled) values (admin, '\x00', true);
  with staff as (
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values
      (inst, 'admin', 'المدير الثاني', 'a2@pb.test', null),
      (inst, 'dean', 'عميد الهندسة', 'd@pb.test', 'هندسة')
    returning id)
  insert into nazaha.admin_totp(account_id, secret, enabled) select id, '\x00', true from staff;
  admin_token := nazaha.issue_login(admin, '{}')->>'token';
  update nazaha.auth_sessions set mfa = true where account_id = admin;

  insert into nazaha.accounts(institution_id, role, full_name, email)
  values (inst, 'proctor', 'المراقب', 'p@pb.test') returning id into proctor;
  proctor_token := nazaha.issue_login(proctor, '{}')->>'token';

  insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty)
  values (inst, 'student', '9001', 'طالب أول', 'هندسة') returning id into student;
  insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty)
  values (inst, 'student', '9002', 'طالب ثاني', 'هندسة') returning id into student2;
  login := nazaha.issue_login(student, '{"platform":"ios"}');
  student_token := login->>'token'; device := (login->'device'->>'id')::uuid;
  login := nazaha.issue_login(student2, '{"platform":"ios"}');
  student2_token := login->>'token'; device2 := (login->'device'->>'id')::uuid;

  ended := (public.nz_session_open(proctor_token, null, 'رياضيات', 'قاعة 1', 60)->>'id')::uuid;
  perform nazaha.do_checkin(nazaha.auth(proctor_token, array['proctor']), s, device, null),
          nazaha.do_checkin(nazaha.auth(proctor_token, array['proctor']), s, device2, null)
  from nazaha.sessions s where s.id = ended;
  perform public.nz_session_start(proctor_token, ended);
  perform public.nz_student_event(student_token, 'exit_attempt');
  perform public.nz_decide(proctor_token, ended, student, 'violation');
  perform public.nz_student_event(student2_token, 'exit_attempt');
  perform public.nz_decide(proctor_token, ended, student2, 'violation');
  perform public.nz_session_end(proctor_token, ended);
  perform public.nz_student_appeal(student_token, ended, 'ما طلعت من التطبيق');
  perform public.nz_student_appeal(student2_token, ended, 'كان إشعار وصلني بس وما فتحته');

  running := (public.nz_session_open(proctor_token, null, 'فيزياء', 'قاعة 2', 60)->>'id')::uuid;
  perform nazaha.do_checkin(nazaha.auth(proctor_token, array['proctor']), s, device, null)
  from nazaha.sessions s where s.id = running;
  perform public.nz_session_start(proctor_token, running);

  insert into nazaha.platform_owners(email) values ('owner@pb.test');
  owner_token := public.nz_owner_issue('owner@pb.test', 'web', tenant, '22222222-2222-2222-2222-222222222222')->>'owner_token';

  create temporary table seeded as
  select inst as institution, ended as ended_session, admin_token, owner_token,
         jsonb_build_object(
           'token', admin_token,
           'account', jsonb_build_object('id', admin, 'role', 'admin', 'full_name', 'المدير الأول'),
           'institution', jsonb_build_object('id', inst, 'code', 'pb', 'name', 'جامعة الفحص'))::text as admin_me;
end $$;
