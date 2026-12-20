-- فحص 025: بيشتغل بنفس الترحيل، وكل بياناته بتنمسح (rollback داخلي). أي فشل بيلغي الترحيل كامل.
do $t$
declare inst uuid; t_demo text; t_dean text; t_dean2 text; t_p text; t_adm text; o jsonb; sid uuid; sid_bots uuid; dean uuid; dean2 uuid; adm uuid; st uuid;
  r jsonb; l jsonb; msg text := ''; ok boolean;
begin
  begin
    select id into inst from nazaha.institutions where code='demo';
    -- T1 دخول تجريبي للوحة
    t_demo := public.nz_demo_admin_login('{}')->>'token';
    r := public.nz_admin_report(t_demo, current_date-3, current_date);
    msg := msg || 'T1 demo admin report ok; ';
    -- T2 التجريبي قراءة فقط
    begin perform public.nz_admin_upsert_staff(t_demo, null, 'x', 'x@x.jo', null, 'proctor'); raise exception 'T2 FAIL';
    exception when others then if sqlerrm <> 'NZ_DEMO_READONLY' then raise exception 'T2 FAIL %', sqlerrm; end if; end;
    msg := msg || 'T2 readonly; ';
    -- جلستين: وحدة فيها طالبين علوم + بوتات، وثانية بوتات بس
    t_p := public.nz_demo_login('proctor','{}')->>'token';
    o := public.nz_session_open(t_p, null, 'فيزياء', 'قاعة 7', 60); sid := coalesce((o->>'id')::uuid, (o->'session'->>'id')::uuid);
    perform public.nz_demo_add_bots(t_p, sid, 5);
    for i in 1..2 loop
      insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, is_demo)
      values (inst, 'student', '77' || nazaha.random_digits(5), 'طالب علوم ' || i, 'كلية فحص ٠٢٥', true) returning id into st;
      insert into nazaha.session_students(session_id, account_id, seat, ble_id) values (sid, st, 'Z' || i, 30000 + i);
    end loop;
    perform public.nz_session_start(t_p, sid);
    perform public.nz_decide(t_p, sid, st, 'violation', 'فحص');
    o := public.nz_session_open(t_p, null, 'بوتات فقط', 'قاعة 8', 60); sid_bots := coalesce((o->>'id')::uuid, (o->'session'->>'id')::uuid);
    perform public.nz_demo_add_bots(t_p, sid_bots, 5);
    -- مسؤول كلية العلوم
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (inst,'dean','عميد العلوم فحص','dean-check@x.jo','كلية فحص ٠٢٥') returning id into dean;
    t_dean := nazaha.issue_login(dean,'{}')->>'token';
    -- T3 بدون تحقق بخطوتين ممنوع
    begin perform public.nz_admin_report(t_dean, current_date, current_date); raise exception 'T3 FAIL';
    exception when others then if sqlerrm <> 'NZ_2FA_REQUIRED' then raise exception 'T3 FAIL %', sqlerrm; end if; end;
    msg := msg || 'T3 dean needs 2fa; ';
    insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (dean, extensions.gen_random_bytes(20), true, 0);
    -- T4 التقرير فيه طلاب كليته بس
    r := public.nz_admin_report(t_dean, current_date-3, current_date);
    if (r->'totals'->>'students')::int <> 2 or (r->'totals'->>'violations')::int <> 1 or jsonb_array_length(r->'by_faculty') <> 1 or r->>'scope' <> 'كلية فحص ٠٢٥'
      then raise exception 'T4 FAIL %', r->'totals'; end if;
    msg := msg || 'T4 report scoped ' || (r->'totals')::text || '; ';
    -- T5 قائمة الجلسات: جلسة العلوم بس، بعدد طلاب كليته
    l := public.nz_admin_sessions(t_dean, current_date-3, current_date);
    if jsonb_array_length(l) <> 1 or (l->0->>'students')::int <> 2 then raise exception 'T5 FAIL %', l; end if;
    msg := msg || 'T5 sessions scoped; ';
    -- T6 المحضر: طلاب كليته بس، وجلسة البوتات ممنوعة
    r := public.nz_admin_session_detail(t_dean, sid);
    if jsonb_array_length(r->'students') <> 2 then raise exception 'T6 FAIL %', jsonb_array_length(r->'students'); end if;
    if exists (select 1 from jsonb_array_elements(r->'events') e where e->>'student' like 'بوت%' or e->>'student_number' like '8%') then raise exception 'T6 FAIL events leak'; end if;
    begin perform public.nz_admin_session_detail(t_dean, sid_bots); raise exception 'T6b FAIL';
    exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise exception 'T6b FAIL %', sqlerrm; end if; end;
    msg := msg || 'T6 record scoped; ';
    -- T7 مسؤول الكلية ما بيوصل لصفحات المدير ولا لقرارات القاعة
    begin perform public.nz_admin_list(t_dean, 'students'); raise exception 'T7 FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T7 FAIL %', sqlerrm; end if; end;
    begin perform public.nz_admin_upsert_staff(t_dean, null, 'x', 'y@x.jo', null, 'dean', true, null, 'كلية فحص ٠٢٥'); raise exception 'T7b FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T7b FAIL %', sqlerrm; end if; end;
    begin perform public.nz_session_state(t_dean, sid); raise exception 'T7c FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T7c FAIL %', sqlerrm; end if; end;
    begin perform public.nz_admin_overview(t_dean); raise exception 'T7d FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T7d FAIL %', sqlerrm; end if; end;
    msg := msg || 'T7 dean blocked from admin pages; ';
    -- T8 مدير حقيقي: لازم كلية لمسؤول الكلية، وبعدين بيضيفه
    insert into nazaha.institutions(code,name) values ('chk-025','جامعة فحص') returning id into inst;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (inst,'admin','مدير فحص','adm@chk.jo') returning id into adm;
    insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (adm, extensions.gen_random_bytes(20), true, 0);
    t_adm := nazaha.issue_login(adm,'{}')->>'token';
    begin perform public.nz_admin_upsert_staff(t_adm, null, 'عميد', 'd@chk.jo', null, 'dean'); raise exception 'T8 FAIL'; exception when others then if sqlerrm <> 'NZ_FACULTY_REQUIRED' then raise exception 'T8 FAIL %', sqlerrm; end if; end;
    dean2 := (public.nz_admin_upsert_staff(t_adm, null, 'عميد', 'd@chk.jo', null, 'dean', true, null, 'كلية الطب')->>'id')::uuid;
    if not exists (select 1 from jsonb_array_elements(public.nz_admin_list(t_adm,'proctors')) e where e->>'role'='dean') then raise exception 'T8b FAIL'; end if;
    msg := msg || 'T8 admin adds dean; ';
    -- T9 مسؤول كلية بجامعة ثانية ما بيشوف ولا إشي من الجامعة التجريبية
    insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (dean2, extensions.gen_random_bytes(20), true, 0);
    t_dean2 := nazaha.issue_login(dean2,'{}')->>'token';
    if (public.nz_admin_report(t_dean2, current_date-3, current_date)->'totals'->>'sessions')::int <> 0 then raise exception 'T9 FAIL'; end if;
    begin perform public.nz_admin_session_detail(t_dean2, sid); raise exception 'T9b FAIL'; exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise exception 'T9b FAIL %', sqlerrm; end if; end;
    msg := msg || 'T9 other uni isolated; ';
    -- T10 المدير الحقيقي ما تأثر: بيقدر يعدّل
    perform public.nz_admin_upsert_staff(t_adm, null, 'مراقب', 'p@chk.jo', null, 'proctor');
    -- T11 المراقب لسه بيشتغل عادي
    perform public.nz_session_state(t_p, sid);
    msg := msg || 'T10-11 admin & proctor unaffected';
    raise exception 'CHECK_OK %', msg;
  exception when others then
    if sqlerrm not like 'CHECK_OK%' then raise; end if;
    raise notice '%', sqlerrm;
  end;
end $t$;
