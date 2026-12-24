-- Account deletion (053): the sign-in identity goes, the university's exam record stays, and no
-- sign-in path brings the old account back. Everything is rolled back.

create function pg_temp.refusal(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  return 'NO_ERROR';
exception when others then return sqlerrm;
end $f$;

-- What is left of an account's sign-in identity; 0 means nothing.
create function pg_temp.identity_left(p_account uuid) returns int language sql as $f$
  select (select count(*) from nazaha.devices where account_id = p_account)::int
       + (select count(*) from nazaha.auth_sessions where account_id = p_account)::int
       + (select count(*) from nazaha.admin_totp where account_id = p_account)::int
       + (select count(*) from nazaha.medical_exceptions where account_id = p_account)::int
       + (select count(*) from nazaha.events where account_id = p_account and type in ('login', 'self_enrolled', 'new_phone', 'device_revoked'))::int
       + (select count(*) from nazaha.accounts where id = p_account
            and (password_hash is not null or verify_code_hash is not null or verify_code_expires_at is not null or active))::int
$f$;

do $t$
declare
  ix nazaha.institutions; io nazaha.institutions; ie uuid; ip uuid;
  ad uuid; pr uuid; ta text; tp text; tok text; s_old uuid; s_live uuid;
  a1 uuid; a2 uuid; a3 uuid; r jsonb; x text; c1 text; n_events bigint;
begin
  begin
    -- X: Microsoft/Google, enrols students by itself. O: the same, roster only. E: emailed code. P: passwords.
    insert into nazaha.institutions(code, name, email_domain, login_method, ms_auto_enroll)
      values ('zz53x', 'جامعة أ', 'zz53x.test', 'microsoft', true) returning * into ix;
    insert into nazaha.institutions(code, name, email_domain, login_method, ms_auto_enroll)
      values ('zz53o', 'جامعة ب', 'zz53o.test', 'microsoft', false) returning * into io;
    insert into nazaha.institutions(code, name, email_domain, login_method, ms_auto_enroll)
      values ('zz53e', 'جامعة ج', 'zz53e.test', 'email_code', true) returning id into ie;
    insert into nazaha.institutions(code, name, login_method) values ('zz53p', 'جامعة د', 'password') returning id into ip;

    -- 1. Only the server side reaches the eraser.
    if has_function_privilege('anon', 'nazaha.erase_identity(uuid)', 'execute')
       or has_function_privilege('authenticated', 'nazaha.erase_identity(uuid)', 'execute')
       or has_function_privilege('public', 'nazaha.erase_identity(uuid)', 'execute') then raise exception 'eraser open'; end if;
    if (select count(*) from pg_proc p where p.oid in ('nazaha.erase_identity(uuid)'::regprocedure, 'public.nz_delete_account(text)'::regprocedure)
          and p.prosecdef and p.proconfig @> array['search_path=""']) <> 2 then raise exception 'definer or search_path missing'; end if;

    -- 2. Microsoft/Google: a student with an exam record deletes the account.
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ix.id, 'proctor', 'مراقب', 'p@zz53x.test') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    insert into nazaha.sessions(institution_id, opened_by, duration_min, status, join_code, ble_code, ended_at)
      values (ix.id, pr, 60, 'ended', 'ZZ53OLD', 5301, now()) returning id into s_old;
    insert into nazaha.sessions(institution_id, opened_by, duration_min, status, join_code, ble_code, started_at, ends_at)
      values (ix.id, pr, 60, 'running', 'ZZ53LIV', 5302, now(), now() + interval '1 hour') returning id into s_live;
    insert into nazaha.session_proctors(session_id, account_id) values (s_live, pr);

    r := nazaha.external_login(ix, '5300001@std.zz53x.test', '{"platform":"ios","model":"iPhone"}', 'طالب أول', true, 'microsoft');
    a1 := (r->'account'->>'id')::uuid; tok := r->>'token';
    insert into nazaha.session_students(session_id, account_id, ble_id, state, violation) values (s_old, a1, 1, 'finished', true);
    insert into nazaha.events(session_id, account_id, type, source) values (s_old, a1, 'exit_attempt', 'device');
    insert into nazaha.appeals(institution_id, session_id, account_id, text) values (ix.id, s_old, a1, 'أعترض على تسجيل المخالفة في هذا الامتحان');
    insert into nazaha.medical_exceptions(account_id, note) values (a1, 'ملاحظة');
    insert into nazaha.login_attempts(key, ok) values ('zz53x:5300001', false), ('zz53x:5300001@std.zz53x.test', false);

    -- In a running exam the account cannot be deleted, and nothing is touched.
    insert into nazaha.session_students(session_id, account_id, ble_id, state) values (s_live, a1, 1, 'checked_in');
    x := pg_temp.refusal(format('select public.nz_delete_account(%L)', tok));
    if x <> 'NZ_IN_EXAM' then raise exception 'in exam: %', x; end if;
    if (select email is null or deleted_at is not null from nazaha.accounts where id = a1) then raise exception 'in exam: account changed'; end if;
    update nazaha.session_students set state = 'finished' where session_id = s_live and account_id = a1;

    perform public.nz_delete_account(tok);
    if pg_temp.identity_left(a1) <> 0 then raise exception 'identity left: %', pg_temp.identity_left(a1); end if;
    if not exists (select 1 from nazaha.accounts where id = a1 and email is null and deleted_at is not null
                     and full_name = 'طالب أول' and university_number = '5300001') then raise exception 'record row wrong'; end if;
    if (select count(*) from nazaha.session_students where account_id = a1) <> 2
       or (select count(*) from nazaha.appeals where account_id = a1) <> 1
       or not exists (select 1 from nazaha.events where account_id = a1 and type = 'exit_attempt')
       or (select count(*) from nazaha.events where account_id = a1 and type = 'account_deleted') <> 1 then raise exception 'exam record lost'; end if;
    if exists (select 1 from nazaha.login_attempts where key like 'zz53x:5300001%') then raise exception 'attempts kept'; end if;
    if pg_temp.refusal(format('select nazaha.auth(%L)', tok)) <> 'NZ_AUTH' then raise exception 'old token works'; end if;

    -- The same address signs in again: a new account, the old row untouched and still deleted.
    r := nazaha.external_login(ix, '5300001@std.zz53x.test', '{"platform":"ios"}', 'طالب أول', true, 'google');
    a2 := (r->'account'->>'id')::uuid;
    if a2 = a1 or r->'account'->>'university_number' <> '5300001' then raise exception 'old account came back: %', r; end if;
    if pg_temp.identity_left(a1) <> 0 or (select deleted_at is null from nazaha.accounts where id = a1) then raise exception 'old row revived'; end if;
    if exists (select 1 from nazaha.session_students where account_id = a2) or exists (select 1 from nazaha.appeals where account_id = a2)
       then raise exception 'new account inherited the record'; end if;
    if public.nz_find_student(tp, s_live, '5300001')->>'state' is not null then raise exception 'proctor finds the deleted row'; end if;
    -- A number stays unique among live accounts.
    x := pg_temp.refusal(format('insert into nazaha.accounts(institution_id, role, university_number, full_name) values (%L, %L, %L, %L)', ix.id, 'student', '5300001', 'مكرر'));
    if x not like '%accounts_number_uq%' then raise exception 'duplicate live number: %', x; end if;

    -- 3. A student who enrolled himself and never sat an exam leaves nothing.
    r := nazaha.external_login(ix, '5300002@std.zz53x.test', '{"platform":"ios"}', 'طالب ثان', true, 'microsoft');
    a3 := (r->'account'->>'id')::uuid;
    select count(*) into n_events from nazaha.events where account_id is null;
    perform public.nz_delete_account(r->>'token');
    if exists (select 1 from nazaha.accounts where id = a3) or exists (select 1 from nazaha.accounts where email = '5300002@std.zz53x.test') then raise exception 'empty account kept'; end if;
    if (select count(*) from nazaha.events where account_id is null) <> n_events then raise exception 'orphan events left'; end if;
    if (nazaha.external_login(ix, '5300002@std.zz53x.test', '{}', null, true, 'microsoft')->'account'->>'id')::uuid = a3 then raise exception 'empty account id reused'; end if;

    -- 4. Roster only: after deletion the address is refused until the university lists the student again.
    insert into nazaha.accounts(institution_id, role, full_name, email) values (io.id, 'admin', 'مدير', 'a@zz53o.test') returning id into ad;
    ta := nazaha.issue_login(ad, '{}')->>'token';
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true);
    update nazaha.auth_sessions set mfa = true where account_id = ad;
    perform public.nz_admin_import_students(ta, '[{"number":"5300003","name":"من الكشف","email":"5300003@std.zz53o.test"}]');
    r := nazaha.external_login(io, '5300003@std.zz53o.test', '{}', null, false, 'microsoft');
    a1 := (r->'account'->>'id')::uuid;
    perform public.nz_delete_account(r->>'token');
    if not exists (select 1 from nazaha.accounts where id = a1 and deleted_at is not null and email is null) then raise exception 'roster row not kept as record'; end if;
    x := pg_temp.refusal(format('select nazaha.external_login(i, %L, %L, null, false, %L) from nazaha.institutions i where i.id = %L', '5300003@std.zz53o.test', '{}', 'microsoft', io.id));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'roster only: %', x; end if;
    if (select count(*) from nazaha.accounts where institution_id = io.id and role = 'student') <> 1 then raise exception 'roster only: account made'; end if;
    r := public.nz_admin_import_students(ta, '[{"number":"5300003","name":"من الكشف","email":"5300003@std.zz53o.test"}]');
    if (r->>'new')::int <> 1 or (select deleted_at is null or active from nazaha.accounts where id = a1) then raise exception 'import reopened the old row: %', r; end if;
    r := nazaha.external_login(io, '5300003@std.zz53o.test', '{}', null, false, 'microsoft');
    if (r->'account'->>'id')::uuid = a1 then raise exception 'roster: old account came back'; end if;

    -- 5. Emailed code: no "reactivate"; the address enrols as new.
    c1 := public.nz_email_code_request('5300004@zz53e.test', '203.0.113.53')->>'code';
    r := public.nz_email_code_verify('5300004@zz53e.test', c1, '{"platform":"ios"}');
    a1 := (r->'account'->>'id')::uuid;
    insert into nazaha.sessions(institution_id, opened_by, duration_min, status, join_code, ble_code, ended_at)
      values (ie, pr, 60, 'ended', 'ZZ53EML', 5303, now()) returning id into s_old;
    insert into nazaha.session_students(session_id, account_id, ble_id, state) values (s_old, a1, 1, 'finished');
    perform public.nz_delete_account(r->>'token');
    if pg_temp.identity_left(a1) <> 0 or not exists (select 1 from nazaha.accounts where id = a1 and email is null and deleted_at is not null) then raise exception 'email code: identity left'; end if;
    if exists (select 1 from nazaha.email_codes where email_hash = nazaha.email_hash('5300004@zz53e.test')) then raise exception 'codes kept'; end if;
    if (select action from nazaha.email_code_plan('5300004@zz53e.test')) <> 'enrol' then raise exception 'plan: %', (select action from nazaha.email_code_plan('5300004@zz53e.test')); end if;
    c1 := public.nz_email_code_request('5300004@zz53e.test', '203.0.113.54')->>'code';
    r := public.nz_email_code_verify('5300004@zz53e.test', c1);
    if r->>'token' is null or (r->'account'->>'id')::uuid = a1 or (select deleted_at is null from nazaha.accounts where id = a1) then raise exception 'email code: old account came back: %', r; end if;
    update nazaha.institutions set ms_auto_enroll = false where id = ie;
    perform public.nz_delete_account(r->>'token');
    if public.nz_email_code_request('5300004@zz53e.test', '203.0.113.55') <> '{"send": false}'::jsonb then raise exception 'roster-only university sent a code'; end if;

    -- 6. Password: the number and the old password stop working; a new file row is a new account.
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ip, 'admin', 'مدير', 'a@zz53p.test') returning id into ad;
    ta := nazaha.issue_login(ad, '{}')->>'token';
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true);
    update nazaha.auth_sessions set mfa = true where account_id = ad;
    perform public.nz_admin_import_students(ta, '[{"number":"5300005","name":"طالب كلمة مرور"}]');
    c1 := public.nz_admin_issue_codes(ta)->'codes'->0->>'code';
    r := public.nz_activate('zz53p', '5300005', c1, 'Password53', '{"platform":"android"}');
    a1 := (r->'account'->>'id')::uuid;
    insert into nazaha.sessions(institution_id, opened_by, duration_min, status, join_code, ble_code, ended_at)
      values (ip, ad, 60, 'ended', 'ZZ53PWD', 5304, now()) returning id into s_old;
    insert into nazaha.session_students(session_id, account_id, ble_id, state) values (s_old, a1, 1, 'finished');
    if public.nz_login('zz53p', '5300005', 'wrong-one')->>'error' <> 'NZ_BAD_LOGIN' then raise exception 'password check'; end if;
    perform public.nz_delete_account(r->>'token');
    if pg_temp.identity_left(a1) <> 0 then raise exception 'password: identity left'; end if;
    if exists (select 1 from nazaha.login_attempts where key in ('zz53p:5300005', 'act:zz53p:5300005')) then raise exception 'password: attempts kept'; end if;
    if public.nz_login('zz53p', '5300005', 'Password53')->>'error' <> 'NZ_BAD_LOGIN' then raise exception 'old password works'; end if;
    if public.nz_activate('zz53p', '5300005', c1, 'Password54')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'old code works'; end if;
    if jsonb_array_length(public.nz_admin_issue_codes(ta)->'codes') <> 0 then raise exception 'code issued for a deleted account'; end if;
    r := public.nz_admin_import_students(ta, '[{"number":"5300005","name":"طالب كلمة مرور"}]');
    if (r->>'new')::int <> 1 then raise exception 'password: import %', r; end if;
    c1 := public.nz_admin_issue_codes(ta)->'codes'->0->>'code';
    r := public.nz_activate('zz53p', '5300005', c1, 'Password55');
    if r->>'token' is null or (r->'account'->>'id')::uuid = a1 or pg_temp.identity_left(a1) <> 0 then raise exception 'password: old account came back: %', r; end if;
    if (public.nz_login('zz53p', '5300005', 'Password55')->'account'->>'id')::uuid = a1 then raise exception 'password: login reached the old row'; end if;

    -- 7. Staff: sign-in data goes, the row stays on the university's staff list and cannot sign in.
    perform public.nz_delete_account(tp);
    if pg_temp.identity_left(pr) <> 0 or not exists (select 1 from nazaha.accounts where id = pr and email = 'p@zz53x.test' and deleted_at is not null) then raise exception 'staff'; end if;
    x := pg_temp.refusal(format('select nazaha.external_login(i, %L, %L, null, true, %L) from nazaha.institutions i where i.id = %L', 'p@zz53x.test', '{}', 'microsoft', ix.id));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'deleted staff signed in: %', x; end if;

    -- 8. A row deleted under the old rule is cleaned by the same eraser and keeps its deletion date.
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email, active, deleted_at)
      values (ix.id, 'student', '5300009', 'قديم', '5300009@std.zz53x.test', false, '2026-01-01') returning id into a1;
    insert into nazaha.devices(account_id, platform, qr_secret, revoked_at) values (a1, 'ios', 'x', now());
    perform nazaha.erase_identity(a1);
    if pg_temp.identity_left(a1) <> 0 or not exists (select 1 from nazaha.accounts where id = a1 and email is null and deleted_at = '2026-01-01') then raise exception 'old deletion not cleaned'; end if;

    raise exception 'ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'ROLLBACK_OK' then raise; end if;
  end;
  raise notice '053 ok';
end $t$;
