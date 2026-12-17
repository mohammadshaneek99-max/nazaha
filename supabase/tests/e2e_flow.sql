-- قبل التشغيل عرّف كلمات مرور حسابات demo (لا تُحفظ في المستودع):
--   select set_config('nz.student_pw','...',false), set_config('nz.proctor_pw','...',false),
--          set_config('nz.admin_pw','...',false), set_config('nz.verify_code','...',false);
-- اختبار شامل لمسار الامتحان كاملاً عبر نفس الدوال التي يستدعيها التطبيق.
-- يُنشئ جلسة اختبار ثم يحذفها في النهاية. يُرجع جدول نتائج (step, ok, info).
create temp table if not exists t_results(step int, name text, ok boolean, info text);
truncate t_results;

do $$
declare
  r jsonb; st jsonb; ps jsonb;
  t_student text; t_student2 text; t_proctor text; t_admin text;
  dev uuid; sec text; dev2 uuid;
  v_step bigint; qr text; v_sess uuid; v_acc uuid; v_acc2 uuid; code text;
  n int := 0;
  procedure_ok boolean;
begin
  -- 1) دخول الطالب
  r := public.nz_login('demo', '2021453', current_setting('nz.student_pw'), '{"platform":"android","model":"Test Pixel"}');
  t_student := r->>'token'; dev := (r->'device'->>'id')::uuid; sec := r->'device'->>'qr_secret';
  v_acc := (r->'account'->>'id')::uuid;
  insert into t_results values (1, 'student login', t_student is not null and length(t_student) = 64, r->'account'->>'full_name');

  -- 2) كلمة مرور خاطئة
  begin
    perform public.nz_login('demo', '2021453', 'wrong-pass', '{}');
    insert into t_results values (2, 'bad password rejected', false, 'accepted!');
  exception when others then
    insert into t_results values (2, 'bad password rejected', sqlerrm = 'NZ_BAD_LOGIN', sqlerrm);
  end;

  -- 3) تفعيل طالب جديد برمز التفعيل
  begin
    r := public.nz_activate('demo', '2023007', '0000000000', 'NewPass123', '{"platform":"ios"}');
    insert into t_results values (3, 'activation wrong code rejected', false, 'accepted!');
  exception when others then
    insert into t_results values (3, 'activation wrong code rejected', sqlerrm = 'NZ_BAD_ACTIVATION', sqlerrm);
  end;
  r := public.nz_activate('demo', '2023007', current_setting('nz.verify_code'), 'NewPass123', '{"platform":"ios","model":"iPhone"}');
  t_student2 := r->>'token'; dev2 := (r->'device'->>'id')::uuid; v_acc2 := (r->'account'->>'id')::uuid;
  insert into t_results values (4, 'activation ok', t_student2 is not null, r->'account'->>'full_name');

  -- 5) طالب بلا جلسة
  st := public.nz_student_state(t_student, 80, 'idle', false, true);
  insert into t_results values (5, 'student no session', st->'session' = 'null'::jsonb, st::text);

  -- 6) دخول المراقب + فتح جلسة
  r := public.nz_login('demo', 'proctor@nazaha.demo', current_setting('nz.proctor_pw'), '{"platform":"android"}');
  t_proctor := r->>'token';
  insert into t_results values (6, 'proctor login (email)', r->'account'->>'role' = 'proctor', r->'account'->>'full_name');

  -- 7) الطالب لا يستطيع فتح جلسة
  begin
    perform public.nz_session_open(t_student, null, 'x', 'y', 60);
    insert into t_results values (7, 'student cannot open session', false, 'allowed!');
  exception when others then
    insert into t_results values (7, 'student cannot open session', sqlerrm = 'NZ_FORBIDDEN', sqlerrm);
  end;

  r := public.nz_session_open(t_proctor, null, 'تحليل عددي', 'قاعة 204', 60);
  v_sess := (r->>'id')::uuid;
  insert into t_results values (8, 'session opened', v_sess is not null, r::text);

  -- 9) رمز QR كما يولده التطبيق
  v_step := floor(extract(epoch from now()) / 15);
  qr := 'NZ1.' || dev || '.' || v_step || '.' ||
        left(encode(extensions.hmac(convert_to(dev::text || '.' || v_step::text, 'UTF8'), decode(sec,'hex'), 'sha256'),'hex'),16);
  r := public.nz_checkin(t_proctor, v_sess, qr, 'C-14');
  insert into t_results values (9, 'checkin by QR', r->>'full_name' = 'محمد أحمد العمري', r::text);

  -- 10) QR مزوّر
  begin
    perform public.nz_checkin(t_proctor, v_sess, 'NZ1.' || dev || '.' || v_step || '.0000000000000000', 'C-1');
    insert into t_results values (10, 'forged QR rejected', false, 'accepted!');
  exception when others then
    insert into t_results values (10, 'forged QR rejected', sqlerrm = 'NZ_BAD_QR', sqlerrm);
  end;

  -- 11) QR قديم (قبل دقيقتين)
  begin
    perform public.nz_checkin(t_proctor, v_sess, 'NZ1.' || dev || '.' || (v_step - 8) || '.' ||
      left(encode(extensions.hmac(convert_to(dev::text || '.' || (v_step-8)::text, 'UTF8'), decode(sec,'hex'), 'sha256'),'hex'),16), 'C-1');
    insert into t_results values (11, 'expired QR rejected', false, 'accepted!');
  exception when others then
    insert into t_results values (11, 'expired QR rejected', sqlerrm = 'NZ_BAD_QR', sqlerrm);
  end;

  -- 12) تسجيل يدوي للطالب الثاني بالرمز من 6 أرقام
  code := nazaha.manual_code(dev2, floor(extract(epoch from now()) / 60)::bigint);
  r := public.nz_checkin_manual(t_proctor, v_sess, '2023007', code, 'C-15');
  insert into t_results values (12, 'manual code checkin', r->>'full_name' is not null, 'code=' || code);

  -- 13) فحص: جهاز مرصود
  perform public.nz_sweep(t_proctor, v_sess, v_acc2, 'detected', '{"mag":68}');
  ps := public.nz_session_state(t_proctor, v_sess);
  insert into t_results values (13, 'sweep detected -> red first',
    ps->'students'->0->>'status' = 'device_detected', (ps->'counts')::text);

  -- 14) قرار: قبول العذر
  perform public.nz_decide(t_proctor, v_sess, v_acc2, 'excuse', 'سماعة طبية');
  ps := public.nz_session_state(t_proctor, v_sess);
  insert into t_results values (14, 'excuse clears alert', (ps->'counts'->>'red')::int = 0, (ps->'counts')::text);

  -- 15) بدء الامتحان
  r := public.nz_session_start(t_proctor, v_sess);
  insert into t_results values (15, 'session started', r->>'ends_at' is not null, r::text);

  -- 16) نبض الطالب: يرى الجلسة جارية
  st := public.nz_student_state(t_student, 77, 'locked', true, true);
  insert into t_results values (16, 'student sees running + locked',
    st->'session'->>'status' = 'running' and st->'me'->>'status' = 'locked', st->'me'::text);

  -- 17) لا يمكن تبديل الجهاز أثناء الامتحان
  begin
    perform public.nz_login('demo', '2021453', current_setting('nz.student_pw'), '{"platform":"android"}');
    insert into t_results values (17, 'no device switch during exam', false, 'allowed!');
  exception when others then
    insert into t_results values (17, 'no device switch during exam', sqlerrm = 'NZ_IN_EXAM', sqlerrm);
  end;

  -- 18) محاولة خروج → أحمر
  perform public.nz_student_event(t_student, 'exit_attempt', '{"pkg":"com.whatsapp"}', 76);
  ps := public.nz_session_state(t_proctor, v_sess);
  insert into t_results values (18, 'exit attempt -> red',
    exists (select 1 from jsonb_array_elements(ps->'students') e where e->>'status' = 'exit_attempt'), (ps->'counts')::text);

  -- 19) إعادة التفعيل → الطالب يستلم relock
  perform public.nz_decide(t_proctor, v_sess, v_acc, 'reactivate');
  st := public.nz_student_state(t_student, 76, 'unlocked', false, true);
  insert into t_results values (19, 'reactivate -> relock flag', (st->'me'->>'relock')::boolean, st->'me'::text);
  st := public.nz_student_state(t_student, 76, 'locked', true, true);
  insert into t_results values (20, 'relock cleared after lock', not (st->'me'->>'relock')::boolean, st->'me'::text);

  -- 21) طلب إطفاء → موافقة → رمادي
  perform public.nz_student_event(t_student, 'power_request', '{}', 40);
  ps := public.nz_session_state(t_proctor, v_sess);
  insert into t_results values (21, 'power request shows',
    exists (select 1 from jsonb_array_elements(ps->'students') e where e->>'status' = 'power_requested'), '');
  perform public.nz_decide(t_proctor, v_sess, v_acc, 'approve_power');
  ps := public.nz_session_state(t_proctor, v_sess);
  insert into t_results values (22, 'approved -> powered_off',
    exists (select 1 from jsonb_array_elements(ps->'students') e where e->>'status' = 'powered_off'), '');

  -- 23) نبض بالبلوتوث من المراقب
  n := public.nz_ble_seen(t_proctor, v_sess, '[{"b":2,"bat":55,"f":3}]');
  insert into t_results values (23, 'ble heartbeat applied', n = 1, 'rows=' || n);

  -- 24) مخالفة
  perform public.nz_decide(t_proctor, v_sess, v_acc2, 'violation', 'هاتف ثانٍ');
  ps := public.nz_session_state(t_proctor, v_sess);
  insert into t_results values (24, 'violation recorded', ps->'students'->0->>'status' = 'violation', ps->'students'->0->>'full_name');

  -- 25) لوحة المدير
  r := public.nz_login('demo', 'admin', current_setting('nz.admin_pw'), '{"platform":"web"}');
  t_admin := r->>'token';
  r := public.nz_admin_overview(t_admin);
  insert into t_results values (25, 'admin overview', jsonb_array_length(r->'running') >= 1, (r->'today')::text);
  r := public.nz_admin_list(t_admin, 'log', 'violations');
  insert into t_results values (26, 'admin violations log', jsonb_array_length(r) >= 1, r->0->>'student');

  -- 27) المراقب لا يدخل لوحة المدير
  begin
    perform public.nz_admin_overview(t_proctor);
    insert into t_results values (27, 'proctor blocked from admin', false, 'allowed!');
  exception when others then
    insert into t_results values (27, 'proctor blocked from admin', sqlerrm = 'NZ_FORBIDDEN', sqlerrm);
  end;

  -- 28) إنهاء الجلسة → الطالب يرى ended
  perform public.nz_session_end(t_proctor, v_sess);
  st := public.nz_student_state(t_student, 70, 'locked', true, true);
  insert into t_results values (28, 'student sees ended', st->'session'->>'status' = 'ended', st->'session'->>'status');

  -- تنظيف بيانات الاختبار (الحسابات التجريبية تبقى)
  delete from nazaha.sessions where id = v_sess;
  delete from nazaha.events where session_id is null and actor_id in (v_acc, v_acc2) and type = 'login';
  update nazaha.accounts set password_hash = null where id = v_acc2;   -- يبقى ليث بحاجة تفعيل للعرض
  update nazaha.auth_sessions set revoked_at = now() where account_id in (v_acc, v_acc2) and revoked_at is null;
  update nazaha.devices set revoked_at = now(), revoked_reason = 'test' where account_id in (v_acc, v_acc2) and revoked_at is null;
  delete from nazaha.login_attempts;
end $$;

select step, name, ok, left(info, 120) as info from t_results order by step;
