-- Security fixes of 042. Everything is rolled back.
do $t$
declare r jsonb; i uuid; ad uuid; tp text; s uuid; code text; h text := repeat('ab', 32); n int; failed boolean;
begin
  begin
    -- 1. Trial sign-in follows the switch.
    insert into nazaha.app_config(key, value) values ('demo_button', '{"enabled": false}')
      on conflict (key) do update set value = excluded.value;
    if public.nz_demo_login('student')->>'error' is distinct from 'NZ_BAD_LOGIN' then raise exception 'trial student open while off'; end if;
    if public.nz_demo_login('proctor')->>'error' is distinct from 'NZ_BAD_LOGIN' then raise exception 'trial proctor open while off'; end if;
    if public.nz_demo_admin_login()->>'error' is distinct from 'NZ_BAD_LOGIN' then raise exception 'trial admin open while off'; end if;
    if exists (select 1 from nazaha.accounts where is_demo and created_at > now() - interval '5 seconds' and faculty = 'تجربة') then raise exception 'account made while off'; end if;
    delete from nazaha.app_config where key = 'demo_button';
    if public.nz_demo_login('student')->>'error' is distinct from 'NZ_BAD_LOGIN' then raise exception 'open with no setting'; end if;
    insert into nazaha.app_config(key, value) values ('demo_button', '{"enabled": true}');
    if public.nz_demo_login('student')->>'token' is null then raise exception 'trial student closed while on'; end if;
    if public.nz_demo_login('proctor')->>'token' is null then raise exception 'trial proctor closed while on'; end if;
    if public.nz_demo_admin_login()->>'token' is null then raise exception 'trial admin closed while on'; end if;
    if public.nz_demo_login('admin')->>'error' is distinct from 'NZ_BAD_LOGIN' then raise exception 'bad role accepted'; end if;

    -- 2. A token hash is accepted once, and only the server may ask.
    if not public.nz_ms_token_once(h) then raise exception 'first use refused'; end if;
    if public.nz_ms_token_once(h) then raise exception 'second use accepted'; end if;
    if public.nz_ms_token_once('xyz') or public.nz_ms_token_once(null) or public.nz_ms_token_once(upper(h)) then raise exception 'bad hash accepted'; end if;
    insert into nazaha.ms_tokens_used(token_hash, at) values (repeat('cd', 32), now() - interval '2 days');
    perform public.nz_ms_token_once(repeat('ef', 32));
    if exists (select 1 from nazaha.ms_tokens_used where token_hash = repeat('cd', 32)) then raise exception 'old hash kept'; end if;
    if has_function_privilege('anon', 'public.nz_ms_token_once(text)', 'execute')
       or has_function_privilege('authenticated', 'public.nz_ms_token_once(text)', 'execute') then raise exception 'token check open to clients'; end if;
    if not has_function_privilege('service_role', 'public.nz_ms_token_once(text)', 'execute') then raise exception 'server cannot call token check'; end if;
    if has_table_privilege('anon', 'nazaha.ms_tokens_used', 'select') then raise exception 'table open'; end if;

    -- 3. The helper is gone.
    if exists (select 1 from pg_proc where proname = '_patch') then raise exception '_patch still there'; end if;

    -- 4. The verification record carries no proctor name.
    insert into nazaha.institutions(code, name, login_method) values ('zz42', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'اسم المراقب', 'p@zz42.test') returning id into ad;
    tp := nazaha.issue_login(ad, '{}')->>'token';
    s := (public.nz_session_open(tp, null, 'مادة', 'قاعة', 60)->>'id')::uuid;
    select verify_code into code from nazaha.sessions where id = s;
    if code is null then
      code := 'ABCDEF012345'; update nazaha.sessions set verify_code = code where id = s;
    end if;
    r := public.nz_verify_record(code);
    if (r->>'valid')::boolean is not true or r->>'course_name' <> 'مادة' then raise exception 'record not found: %', r; end if;
    if r ? 'proctor' or r::text like '%اسم المراقب%' then raise exception 'proctor name still returned'; end if;
    if (public.nz_verify_record('000000000000')->>'valid')::boolean then raise exception 'unknown code valid'; end if;

    -- 5. Route: same answers, 6000 per address, other addresses and server calls unaffected.
    update nazaha.institutions set email_domain = 'zz42.test' where id = i;
    perform set_config('request.headers', '', true);
    if public.nz_login_route('a@zz42.test')->>'status' <> 'joined' then raise exception 'route joined'; end if;
    if public.nz_login_route('a@nowhere-zz.example')->>'status' <> 'unknown' then raise exception 'route unknown'; end if;
    if exists (select 1 from nazaha.login_attempts where key = 'route') then raise exception 'counted with no address'; end if;
    perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.7"}', true);
    for n in 1..6000 loop perform public.nz_login_route('a@zz42.test'); end loop;
    failed := false;
    begin perform public.nz_login_route('a@zz42.test'); exception when sqlstate '54000' then failed := true; end;
    if not failed then raise exception 'route not limited'; end if;
    if exists (select 1 from nazaha.login_attempts where key like '%@%' and at > now() - interval '1 minute' and key like '%zz42%') then raise exception 'email stored'; end if;
    perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.8"}', true);
    if public.nz_login_route('a@zz42.test')->>'status' <> 'joined' then raise exception 'other address blocked'; end if;
    update nazaha.login_attempts set at = now() - interval '16 minutes' where key = 'route' and ip = '203.0.113.7';
    perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.7"}', true);
    if public.nz_login_route('a@zz42.test')->>'status' <> 'joined' then raise exception 'limit did not lift'; end if;
    failed := false;
    begin perform public.nz_login_route('not-an-email'); exception when sqlstate '22023' then failed := true; end;
    if not failed then raise exception 'bad email accepted'; end if;
    -- A password sign-in from the same address is not blocked by route lookups.
    perform nazaha.rate_check('login:zz42:1');

    raise exception 'ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'ROLLBACK_OK' then raise; end if;
  end;
  raise notice '042 ok';
end $t$;
