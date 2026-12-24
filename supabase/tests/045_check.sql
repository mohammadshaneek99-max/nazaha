-- Owner onboarding: an admin's activation code, the owner's two-step reset and the overview flags.
-- Everything is rolled back.
do $t$
declare i uuid; i2 uuid; im uuid; ad uuid; ad2 uuid; adm uuid; pr uuid; st uuid; dn uuid;
  own text := nazaha.new_token(); ta text; tp text; r jsonb; e jsonb; code text; code2 text; s uuid; n int; failed boolean;
begin
  begin
    insert into nazaha.platform_owners(email) values ('owner@zz45.test');
    insert into nazaha.owner_sessions(token_hash, email, platform, expires_at)
    values (nazaha.hash_token(own), 'owner@zz45.test', 'web', now() + interval '1 hour');
    insert into nazaha.institutions(code, name, login_method) values ('zz45', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz45b', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.institutions(code, name, login_method, ms_tenant_ids)
    values ('zz45m', 'جامعة مايكروسوفت', 'microsoft', array['45454545-4545-4545-4545-454545454545']) returning id into im;

    -- The server-only helper is closed to clients.
    if has_function_privilege('anon', 'nazaha.issue_admin_code(uuid)', 'execute')
       or has_function_privilege('authenticated', 'nazaha.issue_admin_code(uuid)', 'execute') then
      raise exception 'helper open to clients';
    end if;

    -- A new admin of a password university comes with a code; only its hash is stored.
    r := public.nz_owner_add_admin(own, i, 'مدير أول', 'Admin@zz45.test');
    ad := (r->>'id')::uuid; code := r->'activation'->>'code';
    if code !~ '^[2-9A-Z]{5}-[2-9A-Z]{5}$' then raise exception 'code shape: %', r; end if;
    if (r->'activation'->>'expires_at')::timestamptz not between now() + interval '2 days' and now() + interval '4 days' then raise exception 'code expiry'; end if;
    if (select verify_code_hash is null or verify_code_hash = code or position(replace(code, '-', '') in verify_code_hash) > 0
               or password_hash is not null from nazaha.accounts where id = ad) then
      raise exception 'code not hashed at rest';
    end if;
    if public.nz_login('zz45', 'admin@zz45.test', 'whatever-1', '{}')->>'error' <> 'NZ_NEEDS_ACTIVATION' then raise exception 'login before activation'; end if;

    -- The same email in another university cannot use this code.
    ad2 := (public.nz_owner_add_admin(own, i2, 'مدير ثاني', 'admin@zz45.test')->>'id')::uuid;
    if public.nz_activate('zz45b', 'admin@zz45.test', code, 'new-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'code crossed universities'; end if;
    if (select password_hash from nazaha.accounts where id = ad2) is not null then raise exception 'other university activated'; end if;

    -- A wrong code and a weak password are refused; the right code works once.
    if public.nz_activate('zz45', 'admin@zz45.test', 'AAAAA-AAAAA', 'new-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'wrong code accepted'; end if;
    failed := false;
    begin perform public.nz_activate('zz45', 'admin@zz45.test', code, 'short'); exception when others then failed := sqlerrm = 'NZ_WEAK_PASSWORD'; end;
    if not failed then raise exception 'weak password accepted'; end if;
    r := public.nz_activate('zz45', ' ADMIN@zz45.test ', lower(code), 'new-pass-45', '{"platform":"web"}');
    ta := r->>'token';
    if ta is null or r->'account'->>'role' <> 'admin' or r->'account'->>'id' <> ad::text then raise exception 'activation: %', r; end if;
    if (select verify_code_hash is not null or verify_code_expires_at is not null or password_hash is null from nazaha.accounts where id = ad) then
      raise exception 'code kept after use';
    end if;
    if public.nz_activate('zz45', 'admin@zz45.test', code, 'other-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'code used twice'; end if;

    -- The new admin is held at two-step setup, as every admin is.
    failed := false;
    begin perform public.nz_admin_overview(ta); exception when others then failed := sqlerrm = 'NZ_2FA_REQUIRED'; end;
    if not failed then raise exception 'admin in without two-step setup'; end if;
    if public.nz_login('zz45', 'admin@zz45.test', 'new-pass-45', '{}')->>'token' is null then raise exception 'password login after activation'; end if;

    -- A fresh code from the owner drops the password, signs the admin out and replaces the old code.
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true);
    r := public.nz_owner_admin_code(own, ad); code2 := r->>'code';
    if code2 !~ '^[2-9A-Z]{5}-[2-9A-Z]{5}$' or code2 = code then raise exception 'reissue: %', r; end if;
    if (select password_hash from nazaha.accounts where id = ad) is not null then raise exception 'password kept on reissue'; end if;
    if exists (select 1 from nazaha.auth_sessions where account_id = ad and revoked_at is null) then raise exception 'sessions kept on reissue'; end if;
    if not exists (select 1 from nazaha.events where account_id = ad and type = 'admin_code_issued' and source = 'owner'
                   and detail->>'by' = 'owner@zz45.test') then raise exception 'reissue not audited'; end if;
    if not exists (select 1 from nazaha.admin_totp where account_id = ad) then raise exception 'reissue touched two-step'; end if;

    -- An expired code is dead.
    update nazaha.accounts set verify_code_expires_at = now() - interval '1 minute' where id = ad;
    if public.nz_activate('zz45', 'admin@zz45.test', code2, 'new-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'expired code accepted'; end if;

    -- Eight wrong tries close the door for that email, however it is spelled, even for the right code.
    code2 := public.nz_owner_admin_code(own, ad)->>'code';
    delete from nazaha.login_attempts where key = 'act:zz45:admin@zz45.test';
    for n in 1..8 loop
      if public.nz_activate('zz45', case when n % 2 = 0 then 'ADMIN@ZZ45.TEST' else 'admin@zz45.test' end, 'BBBBB-BBBBB', 'new-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then
        raise exception 'try % not refused', n;
      end if;
    end loop;
    failed := false;
    begin perform public.nz_activate('zz45', 'Admin@zz45.test', code2, 'new-pass-45'); exception when others then failed := sqlerrm = 'NZ_RATE'; end;
    if not failed then raise exception 'no rate limit on activation'; end if;
    if (select password_hash from nazaha.accounts where id = ad) is not null then raise exception 'activated while rate limited'; end if;

    -- Only the owner issues codes; only admins of password universities get them.
    failed := false;
    begin perform public.nz_owner_admin_code(ta, ad); exception when others then failed := sqlerrm = 'NZ_FORBIDDEN'; end;
    if not failed then raise exception 'admin token issued a code'; end if;
    failed := false;
    begin perform public.nz_owner_admin_code(null, ad); exception when others then failed := sqlerrm = 'NZ_FORBIDDEN'; end;
    if not failed then raise exception 'no token issued a code'; end if;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email) values (i, 'student', '4501', 'طالب', 's@zz45.test') returning id into st;
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (i, 'dean', 'عميد', 'd@zz45.test', 'هندسة') returning id into dn;
    failed := false;
    begin perform public.nz_owner_admin_code(own, st); exception when others then failed := sqlerrm = 'NZ_NOT_FOUND'; end;
    if not failed then raise exception 'code for a student through the owner'; end if;
    r := public.nz_owner_add_admin(own, im, 'مدير مايكروسوفت', 'admin@zz45m.test'); adm := (r->>'id')::uuid;
    if r->>'activation' is not null or (select verify_code_hash from nazaha.accounts where id = adm) is not null then raise exception 'code in a Microsoft university'; end if;
    failed := false;
    begin perform public.nz_owner_admin_code(own, adm); exception when others then failed := sqlerrm = 'NZ_USE_UNIVERSITY_LOGIN'; end;
    if not failed then raise exception 'reissue in a Microsoft university'; end if;

    -- A proctor who already has a password keeps it when made admin, and gets no code.
    insert into nazaha.accounts(institution_id, role, full_name, email, password_hash)
    values (i, 'proctor', 'مراقب', 'p@zz45.test', extensions.crypt('proctor-pass', extensions.gen_salt('bf', 4))) returning id into pr;
    r := public.nz_owner_add_admin(own, i, 'مراقب صار مدير', 'p@zz45.test');
    if r->>'activation' is not null or (select password_hash is null or role <> 'admin' from nazaha.accounts where id = pr) then raise exception 'promoted proctor: %', r; end if;

    -- Activation by email is for admins only; a student still activates with his number.
    update nazaha.accounts set verify_code_hash = extensions.crypt('CCCCCDDDDD', extensions.gen_salt('bf', 4)),
      verify_code_expires_at = now() + interval '1 day' where id in (st, dn);
    if public.nz_activate('zz45', 's@zz45.test', 'CCCCC-DDDDD', 'new-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'student activated by email'; end if;
    if public.nz_activate('zz45', 'd@zz45.test', 'CCCCC-DDDDD', 'new-pass-45')->>'error' <> 'NZ_BAD_ACTIVATION' then raise exception 'dean activated by email'; end if;
    if public.nz_activate('zz45', '4501', 'CCCCC-DDDDD', 'new-pass-45')->'account'->>'role' <> 'student' then raise exception 'student activation broken'; end if;

    -- Two-step reset: owner only, admins and deans only, audited, signs the account out.
    ta := nazaha.issue_login(ad2, '{}')->>'token';
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad2, '\x00', true);
    update nazaha.auth_sessions set mfa = true where account_id = ad2;
    failed := false;
    begin perform public.nz_owner_reset_admin_2fa(ta, ad); exception when others then failed := sqlerrm = 'NZ_FORBIDDEN'; end;
    if not failed then raise exception 'admin token reset two-step in another university'; end if;
    failed := false;
    begin perform public.nz_owner_reset_admin_2fa(own, st); exception when others then failed := sqlerrm = 'NZ_NOT_FOUND'; end;
    if not failed then raise exception 'two-step reset on a student'; end if;
    perform public.nz_owner_reset_admin_2fa(own, ad2);
    if exists (select 1 from nazaha.admin_totp where account_id = ad2) then raise exception 'two-step kept'; end if;
    if exists (select 1 from nazaha.auth_sessions where account_id = ad2 and revoked_at is null) then raise exception 'sessions kept on reset'; end if;
    if not exists (select 1 from nazaha.events where account_id = ad2 and type = '2fa_reset' and source = 'owner'
                   and detail->>'by' = 'owner@zz45.test') then raise exception 'reset not audited'; end if;
    if not exists (select 1 from nazaha.admin_totp where account_id = ad) then raise exception 'reset reached another account'; end if;

    -- Overview: who can sign in, who has two-step on, and which university has an exam open.
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'proctor', 'مراقب ثاني', 'p@zz45b.test') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    s := (public.nz_session_open(tp, null, 'مادة', 'قاعة', 60)->>'id')::uuid;
    r := public.nz_owner_overview(own);
    select q into e from jsonb_array_elements(r->'institutions') q where q->>'code' = 'zz45';
    if (e->>'running_sessions')::int <> 0 then raise exception 'running sessions leaked: %', e->>'running_sessions'; end if;
    if not exists (select 1 from jsonb_array_elements(e->'admins') x where x->>'id' = ad::text
                   and (x->>'two_factor')::boolean and not (x->>'has_password')::boolean) then raise exception 'admin flags: %', e->'admins'; end if;
    select q into e from jsonb_array_elements(r->'institutions') q where q->>'code' = 'zz45b';
    if (e->>'running_sessions')::int <> 1 then raise exception 'preparing session not counted'; end if;
    if not exists (select 1 from jsonb_array_elements(e->'admins') x where x->>'id' = ad2::text
                   and not (x->>'two_factor')::boolean and not (x->>'has_password')::boolean) then raise exception 'admin flags after reset'; end if;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i2, 'student', '4502', 'طالب ثاني') returning id into st;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s),
      (nazaha.issue_login(st, '{"platform":"ios"}')->'device'->>'id')::uuid, null);
    perform public.nz_session_start(tp, s);
    select q into e from jsonb_array_elements(public.nz_owner_overview(own)->'institutions') q where q->>'code' = 'zz45b';
    if (e->>'running_sessions')::int <> 1 then raise exception 'running session not counted'; end if;
    perform public.nz_session_end(tp, s);
    select q into e from jsonb_array_elements(public.nz_owner_overview(own)->'institutions') q where q->>'code' = 'zz45b';
    if (e->>'running_sessions')::int <> 0 then raise exception 'ended session counted'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
