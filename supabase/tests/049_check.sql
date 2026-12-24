-- Billing: who is counted, periods, currencies, the invoice life cycle and who may reach it.
-- Everything is rolled back. The helper lives in pg_temp and is gone when the session ends.
-- Real concurrency needs two connections: see 049_concurrent_issue.sh.

create function pg_temp.nz_fails(p_sql text, p_error text) returns void
language plpgsql as $f$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm = p_error or sqlstate = p_error then return; end if;
    raise exception 'expected % but got % (%) from: %', p_error, sqlerrm, sqlstate, p_sql;
  end;
  raise exception 'expected % but it succeeded: %', p_error, p_sql;
end $f$;

do $t$
declare
  i uuid; i2 uuid; demo uuid; ad uuid; ad2 uuid; dn uuid; pr uuid; ta text; ta2 text; td text; tp text; ow text;
  st uuid[] := '{}'; dev uuid[] := '{}'; v_id uuid; r jsonb; q jsonb; e jsonb; n int; v_events bigint;
  s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; inv uuid; inv2 uuid; sem uuid;
  v_today date := nazaha.amman_today();
  m_from date := date_trunc('month', nazaha.amman_today() - interval '1 month')::date;
  m_to   date := (date_trunc('month', nazaha.amman_today()) - interval '1 day')::date;
  c_from date := date_trunc('month', nazaha.amman_today())::date;
  c_to   date := (date_trunc('month', nazaha.amman_today()) + interval '1 month - 1 day')::date;
  v_last timestamptz := (date_trunc('month', nazaha.amman_today() - interval '1 month') + interval '10 days 9 hours') at time zone 'Asia/Amman';
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('zz49', 'جامعة الفوترة', 'password') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz49b', 'جامعة ثانية', 'password') returning id into i2;
    select id into demo from nazaha.institutions where code = 'demo';
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz49.test') returning id into ad;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'admin', 'مدير ثاني', 'a@zz49b.test') returning id into ad2;
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (i, 'dean', 'عميد', 'd@zz49.test', 'هندسة') returning id into dn;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true), (ad2, '\x00', true), (dn, '\x00', true);
    ta := nazaha.issue_login(ad, '{}')->>'token'; ta2 := nazaha.issue_login(ad2, '{}')->>'token'; td := nazaha.issue_login(dn, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id in (ad, ad2, dn);
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz49.test') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    for n in 1..7 loop
      insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '490' || n, 'طالب ' || n) returning id into v_id;
      st := st || v_id;
      dev := dev || (nazaha.issue_login(v_id, '{"platform":"ios"}')->'device'->>'id')::uuid;
    end loop;
    insert into nazaha.platform_owners(email) values ('o@zz49.test');
    ow := nazaha.new_token();
    insert into nazaha.owner_sessions(token_hash, email, expires_at) values (nazaha.hash_token(ow), 'o@zz49.test', now() + interval '1 hour');

    -- ---------------------------------------------------------------- 1. who is counted
    -- s1, last month: two phones and one student without a device.
    s1 := (public.nz_session_open(tp, null, 'رياضيات', 'قاعة 1', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s1), dev[1], null);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s1), dev[2], null);
    perform public.nz_mark_no_device(tp, s1, '4903');
    perform public.nz_session_start(tp, s1); perform public.nz_session_end(tp, s1);
    -- s2, last month: opened, a student scanned, never started.
    s2 := (public.nz_session_open(tp, null, 'فيزياء', 'قاعة 2', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s2), dev[4], null);
    -- s3, last month: held while security test mode was on.
    perform public.nz_owner_set_security_test(ow, i, true);
    s3 := (public.nz_session_open(tp, null, 'كيمياء', 'قاعة 3', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s3), dev[5], null);
    perform public.nz_session_start(tp, s3); perform public.nz_session_end(tp, s3);
    perform public.nz_owner_set_security_test(ow, i, false);
    -- s4, last month: the first student again and a new one.
    s4 := (public.nz_session_open(tp, null, 'أحياء', 'قاعة 4', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s4), dev[1], null);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s4), dev[6], null);
    perform public.nz_session_start(tp, s4); perform public.nz_session_end(tp, s4);
    update nazaha.sessions set started_at = v_last, created_at = v_last where id in (s1, s3, s4);
    update nazaha.sessions set created_at = v_last where id = s2;

    if nazaha.active_students(i, m_from, m_to) <> 3 then raise exception 'count: % (expected students 1, 2 and 6)', nazaha.active_students(i, m_from, m_to); end if;
    if not exists (select 1 from nazaha.unbilled_sessions where session_id = s3 and reason = 'security_test') then raise exception 'test-mode session not marked'; end if;
    if exists (select 1 from nazaha.unbilled_sessions where session_id in (s1, s4)) then raise exception 'normal session marked'; end if;

    -- The owner leaves s4 out: student 6 drops out, student 1 is still counted through s1.
    perform pg_temp.nz_fails(format('select public.nz_owner_set_session_billed(%L, %L, false, %L)', ow, s4, ' '), 'NZ_REASON_REQUIRED');
    perform public.nz_owner_set_session_billed(ow, s4, false, 'جلسة تجربة مع الجامعة');
    if nazaha.active_students(i, m_from, m_to) <> 2 then raise exception 'owner exclusion ignored'; end if;
    perform public.nz_owner_set_session_billed(ow, s4, true, null);
    if nazaha.active_students(i, m_from, m_to) <> 3 then raise exception 'owner exclusion not undone'; end if;
    perform pg_temp.nz_fails(format('select public.nz_owner_set_session_billed(%L, %L, true, null)', ow, s3), 'NZ_TEST_MODE_SESSION');
    perform pg_temp.nz_fails(format('select public.nz_owner_set_session_billed(%L, %L, false, %L)', ow, s3, 'سبب واضح'), 'NZ_TEST_MODE_SESSION');
    r := public.nz_owner_period_sessions(ow, i, m_from, m_to);
    if jsonb_array_length(r) <> 3 or (select count(*) from jsonb_array_elements(r) x where x->>'unbilled' = 'security_test') <> 1
       or (select (x->>'students')::int from jsonb_array_elements(r) x where x->>'id' = s1::text) <> 2
       or (select (x->>'no_device')::int from jsonb_array_elements(r) x where x->>'id' = s1::text) <> 1 then
      raise exception 'period sessions: %', r; end if;

    -- Test mode turned on in the middle of an exam leaves that exam out as well.
    s5 := (public.nz_session_open(tp, null, 'لغة', 'قاعة 5', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s5), dev[7], null);
    perform public.nz_session_start(tp, s5);
    -- The owner switch refuses this since 051; a direct change of the setting must still be caught.
    update nazaha.institutions set settings = jsonb_set(coalesce(settings, '{}'), '{security_test}', 'true') where id = i;
    update nazaha.institutions set settings = jsonb_set(settings, '{security_test}', 'false') where id = i;
    perform public.nz_session_end(tp, s5);
    if nazaha.active_students(i, c_from, c_to) <> 0 then raise exception 'mid-exam test mode billed'; end if;
    -- s6, this month, normal: the current period has one billable student.
    s6 := (public.nz_session_open(tp, null, 'تاريخ', 'قاعة 6', 60)->>'id')::uuid;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select x from nazaha.sessions x where id = s6), dev[2], null);
    perform public.nz_session_start(tp, s6); perform public.nz_session_end(tp, s6);
    if nazaha.active_students(i, c_from, c_to) <> 1 then raise exception 'current month'; end if;

    -- The demo university is never billed.
    perform pg_temp.nz_fails(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ow, demo, 'flat', '10', 'JOD', 'month'), 'NZ_DEMO_NOT_BILLED');
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, demo, m_from, m_to), 'NZ_DEMO_NOT_BILLED');
    perform pg_temp.nz_fails(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ow, demo, 'فصل', m_from, m_to), 'NZ_DEMO_NOT_BILLED');
    update nazaha.sessions set institution_id = demo where id = s6;
    if nazaha.active_students(demo, c_from, c_to) <> 0 then raise exception 'demo counted'; end if;
    update nazaha.sessions set institution_id = i where id = s6;

    -- ---------------------------------------------------------------- 2. prices and currencies
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, i, m_from, m_to), 'NZ_BAD_PERIOD');
    foreach r in array array['"usd"', '"دينار"', '""', '"EUR"', 'null']::jsonb[] loop
      perform pg_temp.nz_fails(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ow, i, 'per_active', '0.5', r #>> '{}', 'month'), 'NZ_BAD_CURRENCY');
    end loop;
    foreach r in array array['"-5"', '"abc"', '"0.3335"', '"1e3"', '""', '"1,5"', '"0x10"', '" 1 2"', '"1.5.1"', '"NaN"', 'null']::jsonb[] loop
      perform pg_temp.nz_fails(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ow, i, 'per_active', r #>> '{}', 'JOD', 'month'), 'NZ_BAD_PRICE');
    end loop;
    perform pg_temp.nz_fails(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ow, i, 'flat', '10.125', 'SAR', 'month'), 'NZ_BAD_PRICE');
    perform pg_temp.nz_fails(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ow, i, 'yearly', '1', 'JOD', 'month'), 'NZ_BAD_INPUT');
    perform pg_temp.nz_fails(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ow, i, 'flat', '1', 'JOD', 'year'), 'NZ_BAD_INPUT');
    perform pg_temp.nz_fails(format('update nazaha.institutions set bill_currency = %L where id = %L', 'EUR', i), '23514');
    perform pg_temp.nz_fails(format('update nazaha.institutions set bill_rate = -1 where id = %L', i), '23514');

    perform public.nz_owner_set_billing(ow, i, 'per_active', '0', 'JOD', 'month', null);
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, i, m_from, m_to), 'NZ_NO_PRICE');
    -- Eastern Arabic digits are read as typed.
    perform public.nz_owner_set_billing(ow, i, 'per_active', '٠٫١٢٥', 'JOD', 'month', 'بنك الفحص');
    if (select bill_rate from nazaha.institutions where id = i) <> 0.125 then raise exception 'arabic digits'; end if;

    -- Three students: the total is rounded half up to each currency's smallest unit, in exact decimal arithmetic.
    if nazaha.invoice_quote(i, m_from, m_to)->>'amount' <> '0.375' then raise exception 'JOD keeps three decimals'; end if;
    perform public.nz_owner_set_billing(ow, i, 'per_active', '0.125', 'SAR', 'month', null);
    if nazaha.invoice_quote(i, m_from, m_to)->>'amount' <> '0.38' then raise exception 'SAR rounds to two'; end if;
    perform public.nz_owner_set_billing(ow, i, 'per_active', '0.335', 'AED', 'month', null);
    if nazaha.invoice_quote(i, m_from, m_to)->>'amount' <> '1.01' then raise exception 'AED 1.005 rounds up, as binary floats would not'; end if;
    perform public.nz_owner_set_billing(ow, i, 'per_active', '0.115', 'EGP', 'month', null);
    if nazaha.invoice_quote(i, m_from, m_to)->>'amount' <> '0.35' then raise exception 'EGP 0.345 rounds up'; end if;
    perform public.nz_owner_set_billing(ow, i, 'per_active', '0.5', 'USD', 'month', null);
    q := nazaha.invoice_quote(i, m_from, m_to);
    if q->>'amount' <> '1.50' or q->>'unit_price' <> '0.50' then raise exception 'USD: %', q; end if;
    if nazaha.money_text(1234.5, 3) <> '1,234.500' or nazaha.money_text(1234.5, 2) <> '1,234.50' or nazaha.price_text(0.125, 'SAR') <> '0.125' then raise exception 'money text'; end if;

    -- ---------------------------------------------------------------- 3. periods
    perform public.nz_owner_set_billing(ow, i, 'per_active', '0.5', 'JOD', 'month', 'بنك الفحص، IBAN JO00');
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, i, m_from, m_from + 14), 'NZ_BAD_PERIOD');
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, i, m_from + 1, m_to), 'NZ_BAD_PERIOD');
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, i, c_from, c_to), 'NZ_PERIOD_OPEN');
    perform pg_temp.nz_fails(format('select public.nz_owner_issue_invoice(%L, %L, %L, %L)', ow, i, (c_from + interval '6 months')::date, (c_from + interval '7 months - 1 day')::date), 'NZ_PERIOD_OPEN');
    perform pg_temp.nz_fails(format('select public.nz_owner_issue_invoice(%L, %L, %L, %L)', ow, i, (m_from - interval '1 month')::date, m_from - 1), 'NZ_NOTHING_TO_BILL');
    perform pg_temp.nz_fails(format('select public.nz_owner_issue_invoice(%L, %L, null, %L)', ow, i, m_to), 'NZ_BAD_INPUT');

    -- The overview and the billing page show the same number for the same period.
    r := public.nz_owner_billing(ow);
    select x into e from jsonb_array_elements(r->'institutions') x where x->>'id' = i::text;
    select x into q from jsonb_array_elements(public.nz_owner_overview(ow)->'institutions') x where x->>'id' = i::text;
    if (e->'current'->>'students')::int <> 1 or (q->>'active_students')::int <> 1 or q->'bill_period'->>'from' <> c_from::text
       or e->'current'->>'from' <> c_from::text or e->'current'->>'to' <> c_to::text then raise exception 'current period: % / %', e->'current', q; end if;
    if jsonb_array_length(e->'open') <> 1 or e->'open'->0->>'from' <> m_from::text or (e->'open'->0->>'students')::int <> 3 then raise exception 'open periods: %', e->'open'; end if;

    -- A semester university: only its stated semesters, which never overlap.
    perform public.nz_owner_set_billing(ow, i2, 'flat', '500', 'SAR', 'semester', null);
    perform pg_temp.nz_fails(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ow, i2, m_from, m_to), 'NZ_BAD_PERIOD');
    perform pg_temp.nz_fails(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ow, i2, '', m_from, m_to), 'NZ_BAD_PERIOD');
    perform pg_temp.nz_fails(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ow, i2, 'فصل', m_to, m_from), 'NZ_BAD_PERIOD');
    perform pg_temp.nz_fails(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ow, i2, 'فصل', m_from, m_from + 400), 'NZ_BAD_PERIOD');
    sem := (public.nz_owner_add_period(ow, i2, 'الفصل الأول', m_from - 60, m_to)->>'id')::uuid;
    perform pg_temp.nz_fails(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ow, i2, 'فصل متداخل', m_to, m_to + 30), 'NZ_PERIOD_OVERLAP');
    perform pg_temp.nz_fails(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ow, i2, 'فصل متداخل', m_from - 90, m_from - 60), 'NZ_PERIOD_OVERLAP');
    perform public.nz_owner_add_period(ow, i2, 'الفصل الثاني', m_to + 1, m_to + 100);
    v_id := (public.nz_owner_add_period(ow, i2, 'فصل بالغلط', m_to + 200, m_to + 300)->>'id')::uuid;
    perform public.nz_owner_delete_period(ow, v_id);
    if exists (select 1 from nazaha.billing_periods where id = v_id) then raise exception 'period not deleted'; end if;
    -- A flat price is not charged for a semester in which no exam was held.
    perform pg_temp.nz_fails(format('select public.nz_owner_issue_invoice(%L, %L, %L, %L)', ow, i2, m_from - 60, m_to), 'NZ_NOTHING_TO_BILL');
    update nazaha.sessions set institution_id = i2 where id = s4;
    q := public.nz_owner_preview_invoice(ow, i2, m_from - 60, m_to);
    if q->>'amount' <> '500.00' or q->>'currency' <> 'SAR' or q->>'period_label' <> 'الفصل الأول' or (q->>'basis_count')::int <> 2 then raise exception 'flat semester: %', q; end if;
    perform pg_temp.nz_fails(format('select public.nz_owner_issue_invoice(%L, %L, %L, %L)', ow, i2, m_to + 1, m_to + 100), 'NZ_PERIOD_OPEN');

    -- ---------------------------------------------------------------- 4. preview, issue, one invoice per period
    select count(*) into v_events from nazaha.events;
    q := public.nz_owner_preview_invoice(ow, i, m_from, m_to);
    if (q->>'basis_count')::int <> 2 or q->>'unit_price' <> '0.500' or q->>'amount' <> '1.000' or q->>'currency' <> 'JOD'
       or (q->>'sessions_billed')::int <> 1 or (q->>'sessions_test_mode')::int <> 1 or q ? 'raw' then raise exception 'preview: %', q; end if;
    if exists (select 1 from nazaha.invoices where institution_id = i) or (select count(*) from nazaha.events) <> v_events then raise exception 'preview wrote something'; end if;
    r := public.nz_owner_issue_invoice(ow, i, m_from, m_to); inv := (r->>'id')::uuid;
    if r->>'amount' <> q->>'amount' or r->>'basis_count' <> q->>'basis_count' or r->>'unit_price' <> q->>'unit_price'
       or r->>'number' !~ ('^INV-' || to_char(v_today, 'YYYY') || '-[0-9]{4}$') then raise exception 'issue differs from preview: % / %', r, q; end if;
    perform pg_temp.nz_fails(format('select public.nz_owner_issue_invoice(%L, %L, %L, %L)', ow, i, m_from, m_to), 'NZ_INVOICE_EXISTS');
    perform pg_temp.nz_fails(format('insert into nazaha.invoices(institution_id, number, period_from, period_to, model, amount) values (%L, %L, %L, %L, %L, 1)', i, 'INV-X', m_from, m_to, 'flat'), '23505');
    perform pg_temp.nz_fails(format('insert into nazaha.invoices(institution_id, number, period_from, period_to, model, amount, currency) values (%L, %L, %L, %L, %L, 1.005, %L)', i2, 'INV-Y', m_from, m_to, 'flat', 'SAR'), '23514');
    -- An invoiced exam can no longer be switched in or out of billing, and a price change does not touch the invoice.
    perform pg_temp.nz_fails(format('select public.nz_owner_set_session_billed(%L, %L, false, %L)', ow, s1, 'بعد الإصدار'), 'NZ_INVOICE_EXISTS');
    perform public.nz_owner_set_billing(ow, i, 'per_active', '9', 'USD', 'month', 'بنك الفحص، IBAN JO00');
    if (select amount from nazaha.invoices where id = inv) <> 1.000 or (select currency from nazaha.invoices where id = inv) <> 'JOD' then raise exception 'invoice changed with the price'; end if;

    -- ---------------------------------------------------------------- 5. life cycle, each step on record
    r := public.nz_admin_invoices(ta);
    if jsonb_array_length(r->'invoices') <> 1 or r->'invoices'->0->>'amount' <> '1.000' or r->'totals'->0->>'due' <> '1.000' or r->'totals'->0->>'currency' <> 'JOD' then raise exception 'admin list: %', r; end if;
    perform pg_temp.nz_fails(format('select public.nz_admin_submit_payment(%L, %L, %L, null)', ta, inv, '  '), 'NZ_BAD_INPUT');
    perform public.nz_admin_submit_payment(ta, inv, 'TRX-1', 'حولنا اليوم');
    perform pg_temp.nz_fails(format('select public.nz_admin_submit_payment(%L, %L, %L, null)', ta, inv, 'TRX-2'), 'NZ_INVOICE_STATE');
    perform pg_temp.nz_fails(format('select public.nz_owner_reject_payment(%L, %L, %L)', ow, inv, ''), 'NZ_REASON_REQUIRED');
    perform public.nz_owner_reject_payment(ow, inv, 'الحوالة ما وصلت الحساب');
    e := public.nz_admin_invoices(ta)->'invoices'->0;
    if e->>'status' <> 'due' or e->>'reject_note' <> 'الحوالة ما وصلت الحساب' or e->>'submit_ref' is not null then raise exception 'reject: %', e; end if;
    perform pg_temp.nz_fails(format('select public.nz_owner_reject_payment(%L, %L, %L)', ow, inv, 'مرة ثانية'), 'NZ_INVOICE_STATE');
    perform public.nz_admin_submit_payment(ta, inv, 'TRX-3', null);
    if public.nz_admin_invoices(ta)->'invoices'->0->>'reject_note' is not null then raise exception 'reject note kept after a new claim'; end if;

    perform pg_temp.nz_fails(format('select public.nz_owner_confirm_payment(%L, %L, %L, %L, null, null)', ow, inv, '1.0005', v_today), 'NZ_BAD_PRICE');
    perform pg_temp.nz_fails(format('select public.nz_owner_confirm_payment(%L, %L, %L, %L, null, null)', ow, inv, '0', v_today), 'NZ_BAD_PRICE');
    perform pg_temp.nz_fails(format('select public.nz_owner_confirm_payment(%L, %L, %L, %L, null, null)', ow, inv, '1', v_today + 1), 'NZ_BAD_DATE');
    perform pg_temp.nz_fails(format('select public.nz_owner_confirm_payment(%L, %L, %L, null, null, null)', ow, inv, '1'), 'NZ_BAD_DATE');
    perform pg_temp.nz_fails(format('select public.nz_owner_confirm_payment(%L, %L, %L, %L, null, null)', ow, inv, '0.9', v_today), 'NZ_REASON_REQUIRED');
    perform public.nz_owner_confirm_payment(ow, inv, '1', v_today, 'TRX-3', null);
    e := public.nz_admin_invoices(ta)->'invoices'->0;
    if e->>'status' <> 'paid' or e->>'received_amount' <> '1.000' or e->>'received_on' <> v_today::text then raise exception 'confirm: %', e; end if;
    perform pg_temp.nz_fails(format('select public.nz_owner_confirm_payment(%L, %L, %L, %L, null, null)', ow, inv, '1', v_today), 'NZ_INVOICE_STATE');
    perform pg_temp.nz_fails(format('select public.nz_owner_void_invoice(%L, %L, %L)', ow, inv, 'غلطة'), 'NZ_CANNOT_VOID');
    perform pg_temp.nz_fails(format('select public.nz_owner_unconfirm_payment(%L, %L, null)', ow, inv), 'NZ_REASON_REQUIRED');
    if public.nz_owner_unconfirm_payment(ow, inv, 'أكدت الفاتورة الغلط')->>'status' <> 'submitted' then raise exception 'unconfirm does not return to the claim'; end if;
    if (select received_amount is not null or paid_at is not null or confirmed_by is not null from nazaha.invoices where id = inv) then raise exception 'unconfirm left payment data'; end if;
    perform pg_temp.nz_fails(format('select public.nz_owner_unconfirm_payment(%L, %L, %L)', ow, inv, 'مرتين'), 'NZ_INVOICE_STATE');
    perform public.nz_owner_confirm_payment(ow, inv, '0.900', v_today - 1, 'TRX-3', 'رسوم البنك 0.100');
    r := public.nz_owner_billing(ow);
    select x into e from jsonb_array_elements(r->'institutions') x where x->>'id' = i::text;
    -- The price is now in USD; the money already invoiced stays in JOD and is not added to anything else.
    if e->'totals' <> '[{"currency":"JOD","due":"0.000","received":"0.900","has_due":false}]'::jsonb then raise exception 'totals: %', e->'totals'; end if;
    perform public.nz_owner_unconfirm_payment(ow, inv, 'للفحص');

    perform pg_temp.nz_fails(format('select public.nz_owner_void_invoice(%L, %L, %L)', ow, inv, '  '), 'NZ_REASON_REQUIRED');
    perform public.nz_owner_void_invoice(ow, inv, 'السعر غلط');
    perform pg_temp.nz_fails(format('select public.nz_owner_void_invoice(%L, %L, %L)', ow, inv, 'مرتين'), 'NZ_INVOICE_STATE');
    -- The university still sees the cancelled invoice and why.
    e := public.nz_admin_invoices(ta)->'invoices'->0;
    if e->>'status' <> 'void' or e->>'void_reason' <> 'السعر غلط' or public.nz_admin_invoices(ta)->'totals' <> '[]'::jsonb then raise exception 'void: %', e; end if;
    -- The period is free again and the new invoice takes the next number.
    perform public.nz_owner_set_billing(ow, i, 'per_active', '0.125', 'JOD', 'month', null);
    r := public.nz_owner_issue_invoice(ow, i, m_from, m_to); inv2 := (r->>'id')::uuid;
    if r->>'amount' <> '0.250' or substr(r->>'number', 10)::int <> substr((select number from nazaha.invoices where id = inv), 10)::int + 1 then raise exception 'reissue: %', r; end if;

    r := public.nz_owner_issue_invoice(ow, i2, m_from - 60, m_to);
    perform pg_temp.nz_fails(format('select public.nz_owner_delete_period(%L, %L)', ow, sem), 'NZ_INVOICE_EXISTS');
    r := public.nz_owner_billing(ow)->'totals';
    if (select count(*) from jsonb_array_elements(r) x where x->>'currency' = 'JOD' and x->>'due' = '0.250') <> 1
       or (select count(*) from jsonb_array_elements(r) x where x->>'currency' = 'SAR' and x->>'due' = '500.00') <> 1 then raise exception 'totals by currency: %', r; end if;

    -- Each step left one event with who did it and the values before and after.
    for q in select * from jsonb_array_elements('[["billing_set",10],["billing_period_added",3],["billing_period_deleted",1],["session_billing_set",2],["invoice_issued",3],
        ["invoice_claim_rejected",1],["invoice_paid",2],["invoice_unpaid",2],["invoice_void",1]]'::jsonb) loop
      select count(*) into n from nazaha.events ev where ev.type = q->>0 and ev.source = 'owner' and ev.detail->>'by' = 'o@zz49.test'
        and ev.detail ? 'old' and ev.detail ? 'new' and ev.detail->>'institution' in (i::text, i2::text);
      if n <> (q->>1)::int then raise exception 'events %: % of %', q->>0, n, q->>1; end if;
    end loop;
    if (select count(*) from nazaha.events ev where ev.type = 'invoice_submitted' and ev.actor_id = ad and ev.detail->'new'->>'ref' like 'TRX-%') <> 2 then raise exception 'admin events'; end if;
    select ev.detail into e from nazaha.events ev where ev.type = 'invoice_void' and ev.detail->>'invoice' = inv::text;
    if e->>'reason' <> 'السعر غلط' or e->'old'->>'status' <> 'submitted' or e->'new'->>'status' <> 'void' then raise exception 'void event: %', e; end if;

    -- ---------------------------------------------------------------- 6. who may reach billing
    if exists (select 1 from jsonb_array_elements(public.nz_admin_invoices(ta2)->'invoices') x where x->>'institution_id' = i::text)
       or jsonb_array_length(public.nz_admin_invoices(ta2)->'invoices') <> 1 then raise exception 'another university''s invoices are visible'; end if;
    perform pg_temp.nz_fails(format('select public.nz_admin_submit_payment(%L, %L, %L, null)', ta2, inv2, 'TRX-9'), 'NZ_NOT_FOUND');
    if (select status from nazaha.invoices where id = inv2) <> 'due' then raise exception 'another university altered the invoice'; end if;
    perform pg_temp.nz_fails(format('select public.nz_admin_invoices(%L)', td), 'NZ_FORBIDDEN');
    perform pg_temp.nz_fails(format('select public.nz_admin_submit_payment(%L, %L, %L, null)', td, inv2, 'TRX-9'), 'NZ_FORBIDDEN');
    perform pg_temp.nz_fails(format('select public.nz_admin_invoices(%L)', tp), 'NZ_FORBIDDEN');
    -- A university token, even an admin's, opens no owner function.
    foreach r in array array[
      to_jsonb(format('select public.nz_owner_billing(%L)', ta)),
      to_jsonb(format('select public.nz_owner_preview_invoice(%L, %L, %L, %L)', ta, i, m_from, m_to)),
      to_jsonb(format('select public.nz_owner_issue_invoice(%L, %L, %L, %L)', ta, i, m_from, m_to)),
      to_jsonb(format('select public.nz_owner_set_billing(%L, %L, %L, %L, %L, %L, null)', ta, i, 'flat', '0.001', 'JOD', 'month')),
      to_jsonb(format('select public.nz_owner_add_period(%L, %L, %L, %L, %L)', ta, i, 'فصل', m_from, m_to)),
      to_jsonb(format('select public.nz_owner_delete_period(%L, %L)', ta, sem)),
      to_jsonb(format('select public.nz_owner_period_sessions(%L, %L, %L, %L)', ta, i, m_from, m_to)),
      to_jsonb(format('select public.nz_owner_set_session_billed(%L, %L, false, %L)', ta, s6, 'بدون فوترة')),
      to_jsonb(format('select public.nz_owner_confirm_payment(%L, %L, %L, %L, null, null)', ta, inv2, '0.250', v_today)),
      to_jsonb(format('select public.nz_owner_unconfirm_payment(%L, %L, %L)', ta, inv2, 'سبب واضح')),
      to_jsonb(format('select public.nz_owner_reject_payment(%L, %L, %L)', ta, inv2, 'سبب واضح')),
      to_jsonb(format('select public.nz_owner_void_invoice(%L, %L, %L)', ta, inv2, 'سبب واضح')),
      to_jsonb(format('select public.nz_owner_billing(%L)', ''))] loop
      perform pg_temp.nz_fails(r #>> '{}', 'NZ_FORBIDDEN');
    end loop;
    -- Clients reach the tables and the internal functions through nothing but the checked nz_ functions.
    if has_schema_privilege('anon', 'nazaha', 'usage') or has_table_privilege('anon', 'nazaha.invoices', 'select')
       or has_table_privilege('authenticated', 'nazaha.unbilled_sessions', 'select, insert')
       or has_table_privilege('anon', 'nazaha.billing_periods', 'select, insert')
       or has_function_privilege('anon', 'nazaha.invoice_quote(uuid,date,date)', 'execute')
       or has_function_privilege('authenticated', 'nazaha.billing_event(text,text,jsonb)', 'execute') then raise exception 'billing internals reachable'; end if;
    if exists (select 1 from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
               where ns.nspname = 'public' and p.proname ~ '^nz_(owner_(set_billing|add_period|delete_period|period_sessions|set_session_billed|preview_invoice|issue_invoice|confirm_payment|unconfirm_payment|reject_payment|void_invoice|billing)|admin_(invoices|submit_payment))$'
                 and (not p.prosecdef or p.proconfig is null or not 'search_path=""' = any(p.proconfig))) then raise exception 'function not hardened'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
