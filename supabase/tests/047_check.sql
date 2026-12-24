-- Google Workspace sign-in: the Workspace domain decides the university, the address must be that
-- university's own, enrolment and staff rules are the Microsoft ones, and only the server may ask.
-- Everything is rolled back.

-- The error a statement is refused with, or NO_ERROR.
create function pg_temp.refusal(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  return 'NO_ERROR';
exception when others then return sqlerrm;
end $f$;

do $t$
declare
  hu nazaha.institutions; tok text; a uuid; b uuid; acc uuid; acc2 uuid; r jsonb; e jsonb; n int; x text; fn text;
  ios text := '1234567890-abcdefghij0123456789.apps.googleusercontent.com';
  android text := '1234567890-zyxwvutsrq9876543210.apps.googleusercontent.com';
  h text := repeat('47', 32);
begin
  begin
    select * into hu from nazaha.institutions where code = 'hu';
    insert into nazaha.platform_owners(email, full_name) values ('owner47@hu.edu.jo', 'مالك');
    tok := public.nz_owner_issue('owner47@hu.edu.jo', 'web', hu.ms_tenant_ids[1], '47474747-1111-4111-8111-474747474747')->>'owner_token';
    a := (public.nz_owner_create_institution(tok, 'zz47a', 'جامعة فحص أ', 'zz47a.edu.sa', null, true, 'SA')->>'id')::uuid;
    b := (public.nz_owner_create_institution(tok, 'zz47b', 'جامعة فحص ب', 'zz47b.ac.ae', null, true, 'AE')->>'id')::uuid;

    -- 1. Only the server reaches the sign-in functions, and nobody outside reaches the shared parts.
    foreach fn in array array['public.nz_login_google(text,text,jsonb,text)', 'public.nz_panel_login_google(text,text,jsonb)',
                              'public.nz_id_token_once(text)', 'public.nz_login_external(text,jsonb,text,text)',
                              'public.nz_panel_login_external(text,text,jsonb)'] loop
      if has_function_privilege('anon', fn, 'execute') or has_function_privilege('authenticated', fn, 'execute') then raise exception 'open to clients: %', fn; end if;
      if not has_function_privilege('service_role', fn, 'execute') then raise exception 'server cannot call: %', fn; end if;
    end loop;
    foreach fn in array array['nazaha.external_login(nazaha.institutions,text,jsonb,text,boolean,text)',
                              'nazaha.external_panel_login(nazaha.institutions,text,jsonb)', 'nazaha.google_institution(text,text)'] loop
      if has_function_privilege('anon', fn, 'execute') or has_function_privilege('authenticated', fn, 'execute') then raise exception 'helper open: %', fn; end if;
    end loop;
    if has_table_privilege('anon', 'nazaha.id_tokens_used', 'select') or has_table_privilege('authenticated', 'nazaha.id_tokens_used', 'select') then raise exception 'token table open'; end if;
    if exists (select 1 from pg_proc p where p.oid in ('public.nz_login_google(text,text,jsonb,text)'::regprocedure, 'public.nz_panel_login_google(text,text,jsonb)'::regprocedure,
               'public.nz_id_token_once(text)'::regprocedure, 'public.nz_owner_set_google_domains(text,uuid,text[],boolean)'::regprocedure,
               'public.nz_owner_set_google_clients(text,boolean,text,text)'::regprocedure, 'nazaha.external_login(nazaha.institutions,text,jsonb,text,boolean,text)'::regprocedure,
               'nazaha.external_panel_login(nazaha.institutions,text,jsonb)'::regprocedure)
               and (not p.prosecdef or p.proconfig is null or not p.proconfig @> array['search_path=""'])) then
      raise exception 'a new function is not SECURITY DEFINER with an empty search_path';
    end if;

    -- 2. Before any university lists a Workspace domain, nobody signs in with Google.
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470001@zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'no domains yet: %', x; end if;

    -- 3. The owner lists the domains: cleaned, method becomes google, audited, owner only.
    r := public.nz_owner_set_google_domains(tok, a, array[' ZZ47A.edu.sa ', 'zz47a-med.example', 'zz47a.edu.sa', ''], true);
    if r->'google_domains' <> '["zz47a.edu.sa", "zz47a-med.example"]'::jsonb or r->>'login_method' <> 'google' or (r->>'google_auto_enroll')::boolean is not true then
      raise exception 'set domains: %', r;
    end if;
    select detail into e from nazaha.events where type = 'institution_updated' and detail->>'institution' = a::text order by created_at desc limit 1;
    if e->>'by' <> 'owner47@hu.edu.jo' or e->'changed'->'login_method' <> '["password", "google"]'::jsonb
       or e->'changed'->'google_domains'->1 <> '["zz47a.edu.sa", "zz47a-med.example"]'::jsonb then raise exception 'audit: %', e; end if;
    x := pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', 'not-a-token', a, '{zz47a.edu.sa}'));
    if x <> 'NZ_FORBIDDEN' then raise exception 'no owner: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', tok, gen_random_uuid(), '{zz47x.edu.sa}'));
    if x <> 'NZ_NOT_FOUND' then raise exception 'unknown university: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', tok, (select id from nazaha.institutions where code = 'demo'), '{zz47x.edu.sa}'));
    if x <> 'NZ_DEMO_READONLY' then raise exception 'demo: %', x; end if;
    foreach x in array array['gmail.com', 'edu.sa', 'not a domain', 'localhost'] loop
      if pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', tok, b, array[x])) <> 'NZ_BAD_INPUT' then raise exception 'bad domain accepted: %', x; end if;
    end loop;

    -- 4. A Workspace domain belongs to one university, from whichever side the overlap is tried.
    x := pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', tok, b, '{zz47b.ac.ae,zz47a-med.example}'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'listed by another: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', tok, b, '{zz47a.edu.sa}'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'another university''s mail domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_set_google_domains(%L, %L, %L)', tok, b, '{std.hu.edu.jo}'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'inside HU''s domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_email_domain => %L)', tok, b, 'zz47a-med.example'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'mail domain over a Workspace domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_ms_domains => %L)', tok, b, '{zz47a-med.example}'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'Microsoft domain over a Workspace domain: %', x; end if;
    if (select (google_domains, login_method) is distinct from ('{}'::text[], 'password') from nazaha.institutions where id = b) then raise exception 'refused write left a trace'; end if;
    r := public.nz_owner_set_google_domains(tok, b, '{zz47b.ac.ae}');
    if r->>'login_method' <> 'google' or (r->>'google_auto_enroll')::boolean then raise exception 'B: self-enrolment is off unless asked: %', r; end if;

    -- 5. Students of A enrol themselves, once, into A.
    r := public.nz_login_google(' 4470001@STD.zz47a.edu.sa ', 'ZZ47A.edu.sa', '{"platform":"ios"}', E'  سارة \n أحمد ');
    acc := (r->'account'->>'id')::uuid;
    select to_jsonb(q) into e from nazaha.accounts q where id = acc;
    if r->>'token' is null or r->'institution'->>'code' <> 'zz47a' or e->>'institution_id' <> a::text or e->>'role' <> 'student'
       or e->>'university_number' <> '4470001' or e->>'email' <> '4470001@std.zz47a.edu.sa' or e->>'full_name' <> 'سارة أحمد' then
      raise exception 'self-enrol: % %', r, e;
    end if;
    if (select detail from nazaha.events where account_id = acc and type = 'self_enrolled') is distinct from '{"via": "google"}'::jsonb then raise exception 'enrol event'; end if;
    if (public.nz_login_google('4470001@std.zz47a.edu.sa', 'zz47a.edu.sa')->'account'->>'id')::uuid <> acc then raise exception 'second sign-in made another account'; end if;
    r := public.nz_login_google('4470002@zz47a.edu.sa', 'zz47a.edu.sa', '{}', null);
    if (select (role, university_number, full_name) is distinct from ('student', null, '4470002') from nazaha.accounts where id = (r->'account'->>'id')::uuid) then raise exception 'number on the main domain'; end if;
    -- An address on a second Workspace domain of the same university.
    r := public.nz_login_google('4470003@zz47a-med.example', 'zz47a.edu.sa');
    if (select institution_id from nazaha.accounts where id = (r->'account'->>'id')::uuid) <> a then raise exception 'second Workspace domain'; end if;
    r := public.nz_login_google('4470004@zz47a.edu.sa', 'zz47a-med.example');
    if r->'institution'->>'code' <> 'zz47a' then raise exception 'second domain as hd'; end if;
    -- A student the university added by number takes the address; a number that has another address does not.
    insert into nazaha.accounts(institution_id, role, full_name, university_number) values (a, 'student', 'مضاف بالرقم', '4470010') returning id into acc2;
    if (public.nz_login_google('4470010@std.zz47a.edu.sa', 'zz47a.edu.sa')->'account'->>'id')::uuid <> acc2 then raise exception 'added by number'; end if;
    if (select email from nazaha.accounts where id = acc2) <> '4470010@std.zz47a.edu.sa' then raise exception 'address not kept'; end if;
    insert into nazaha.accounts(institution_id, role, full_name, university_number, email) values (a, 'student', 'له بريد', '4470011', 'other47@std.zz47a.edu.sa');
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470011@std.zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'number with another address: %', x; end if;

    -- 6. Staff are never created by signing in; once the university adds them they sign in.
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L, %L, %L)', 'dr.name47@zz47a.edu.sa', 'zz47a.edu.sa', '{}', 'Dr'));
    if x <> 'NZ_STAFF_NOT_ADDED' then raise exception 'staff: %', x; end if;
    if exists (select 1 from nazaha.accounts where email = 'dr.name47@zz47a.edu.sa') then raise exception 'staff account made'; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (a, 'proctor', 'مراقب', 'dr.name47@zz47a.edu.sa');
    if public.nz_login_google('Dr.Name47@zz47a.edu.sa', 'zz47a.edu.sa')->'account'->>'role' <> 'proctor' then raise exception 'listed staff'; end if;

    -- 7. Deleted and stopped accounts.
    update nazaha.accounts set deleted_at = now(), active = false where id = acc;
    r := public.nz_login_google('4470001@std.zz47a.edu.sa', 'zz47a.edu.sa');
    if r->>'token' is null or (select deleted_at is not null or not active from nazaha.accounts where id = acc) then raise exception 'deleted student not restored'; end if;
    update nazaha.accounts set active = false where id = acc;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470001@std.zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'stopped student: %', x; end if;
    update nazaha.accounts set active = true where id = acc;
    update nazaha.accounts set deleted_at = now() where email = 'dr.name47@zz47a.edu.sa';
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', 'dr.name47@zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'deleted staff: %', x; end if;

    -- 8. B does not let students enrol themselves: only listed accounts, and a deleted one stays deleted.
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470020@zz47b.ac.ae', 'zz47b.ac.ae'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'B self-enrol: %', x; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (b, 'student', 'طالب ب', '4470021@zz47b.ac.ae') returning id into acc2;
    if (public.nz_login_google('4470021@zz47b.ac.ae', 'zz47b.ac.ae')->'account'->>'id')::uuid <> acc2 then raise exception 'B listed student'; end if;
    update nazaha.accounts set deleted_at = now() where id = acc2;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470021@zz47b.ac.ae', 'zz47b.ac.ae'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'B deleted student: %', x; end if;
    update nazaha.accounts set deleted_at = null where id = acc2;

    -- 9. One university never reaches another.
    select count(*) into n from nazaha.accounts;
    -- B's Workspace with an address of A, even one that has an account in A.
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470001@std.zz47a.edu.sa', 'zz47b.ac.ae'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'A address through B: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470021@zz47b.ac.ae', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'B address through A: %', x; end if;
    -- A Workspace nobody joined with, a personal address, HU (which is on Microsoft), and no domain at all.
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470030@nowhere-zz47.example', 'nowhere-zz47.example'));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'unjoined Workspace: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470001@std.zz47a.edu.sa', 'nowhere-zz47.example'));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'A address, unjoined Workspace: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470031@gmail.com', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'foreign address: %', x; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (hu.id, 'proctor', 'مراقب الهاشمية', 'dr47@hu.edu.jo');
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', 'dr47@hu.edu.jo', 'hu.edu.jo'));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'HU through Google: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', 'dr47@hu.edu.jo', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'HU address through A: %', x; end if;
    foreach x in array array['', '*', 'zz47a.edu.sa.evil.example', 'edu.sa'] loop
      if pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470032@zz47a.edu.sa', x)) <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'domain accepted: %', x; end if;
    end loop;
    if pg_temp.refusal(format('select public.nz_login_google(%L, null)', '4470032@zz47a.edu.sa')) <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'no domain accepted'; end if;
    foreach x in array array['', 'no-at-sign', 'two words@zz47a.edu.sa', '@zz47a.edu.sa'] loop
      if pg_temp.refusal(format('select public.nz_login_google(%L, %L)', x, 'zz47a.edu.sa')) <> 'NZ_NOT_ENROLLED' then raise exception 'address accepted: %', x; end if;
    end loop;
    -- A Google university's account cannot come in through Microsoft either.
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L)', '4470001@std.zz47a.edu.sa', '{}', hu.ms_tenant_ids[1]));
    if x not in ('NZ_UNIVERSITY_NOT_JOINED', 'NZ_NOT_ENROLLED') then raise exception 'A through HU tenant: %', x; end if;
    if (select count(*) from nazaha.accounts) <> n + 1 then raise exception 'a refused sign-in made an account'; end if;

    -- 10. The panel takes an admin or a dean of the same university, nobody else.
    insert into nazaha.accounts(institution_id, role, full_name, email) values (a, 'admin', 'مدير أ', 'admin47@zz47a.edu.sa'), (a, 'dean', 'عميد أ', 'dean47@zz47a.edu.sa');
    r := public.nz_panel_login_google('Admin47@zz47a.edu.sa', 'zz47a.edu.sa', '{"platform":"web"}');
    if r->'account'->>'role' <> 'admin' or r->'institution'->>'code' <> 'zz47a' or r->>'token' is null then raise exception 'panel admin: %', r; end if;
    if public.nz_panel_login_google('dean47@zz47a.edu.sa', 'zz47a-med.example', null)->'account'->>'role' <> 'dean' then raise exception 'panel dean'; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_google(%L, %L)', '4470001@std.zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ADMIN' then raise exception 'panel student: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_google(%L, %L)', 'admin47@zz47a.edu.sa', 'zz47b.ac.ae'));
    if x <> 'NZ_NOT_ADMIN' then raise exception 'panel through B: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_google(%L, %L)', 'admin47@zz47a.edu.sa', 'nowhere-zz47.example'));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'panel unjoined: %', x; end if;
    update nazaha.accounts set active = false where email = 'admin47@zz47a.edu.sa';
    x := pg_temp.refusal(format('select public.nz_panel_login_google(%L, %L)', 'admin47@zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_NOT_ADMIN' then raise exception 'panel stopped admin: %', x; end if;

    -- 11. A token hash is accepted once; the Microsoft list is separate and untouched.
    if not public.nz_id_token_once(h) then raise exception 'first use refused'; end if;
    if public.nz_id_token_once(h) then raise exception 'second use accepted'; end if;
    if public.nz_id_token_once('xyz') or public.nz_id_token_once(null) or public.nz_id_token_once(upper(repeat('ab', 32))) then raise exception 'bad hash accepted'; end if;
    insert into nazaha.id_tokens_used(token_hash, at) values (repeat('cd', 32), now() - interval '2 days');
    perform public.nz_id_token_once(repeat('ef', 32));
    if exists (select 1 from nazaha.id_tokens_used where token_hash = repeat('cd', 32)) then raise exception 'old hash kept'; end if;
    if exists (select 1 from nazaha.ms_tokens_used where token_hash = h) or not public.nz_ms_token_once(h) then raise exception 'Microsoft list touched'; end if;

    -- 12. The sign-in screen finds a Google university from an address, and the app gets the client ids.
    r := public.nz_login_route('someone@zz47a-med.example');
    if r->>'status' <> 'joined' or r->>'institution' <> 'zz47a' or r->>'method' <> 'google' then raise exception 'route by Workspace domain: %', r; end if;
    if public.nz_login_route('s@std.zz47a.edu.sa')->>'method' <> 'google' then raise exception 'route by mail domain'; end if;
    r := public.nz_login_route('2647009@std.hu.edu.jo');
    if r->>'institution' <> 'hu' or r->>'method' <> 'microsoft' or r->>'tenant' <> hu.ms_tenant_ids[1] then raise exception 'HU route changed: %', r; end if;
    if public.nz_app_config()->'google' <> '{"enabled": false}'::jsonb then raise exception 'Google on before the owner set it'; end if;
    if pg_temp.refusal(format('select public.nz_owner_set_google_clients(%L, true, %L)', 'not-a-token', ios)) <> 'NZ_FORBIDDEN' then raise exception 'clients: no owner'; end if;
    if pg_temp.refusal(format('select public.nz_owner_set_google_clients(%L, true)', tok)) <> 'NZ_BAD_INPUT' then raise exception 'on without a client'; end if;
    foreach x in array array['evil.example', '123-abc.apps.googleusercontent.com.evil.example', 'GOCSPX-looks-like-a-secret'] loop
      if pg_temp.refusal(format('select public.nz_owner_set_google_clients(%L, true, %L)', tok, x)) <> 'NZ_BAD_INPUT' then raise exception 'client id accepted: %', x; end if;
    end loop;
    perform public.nz_owner_set_google_clients(tok, true, ios, android);
    r := public.nz_app_config();
    if r->'google' <> jsonb_build_object('enabled', true, 'ios_client_id', ios, 'android_client_id', android) then raise exception 'config: %', r->'google'; end if;
    if not (r->'microsoft' ?& array['enabled', 'client_id']) or not r ? 'demo_button' then raise exception 'config lost a key: %', r; end if;
    if not r->'universities' @> '[{"code": "zz47a", "login": "google"}, {"code": "hu", "login": "microsoft"}]'::jsonb then raise exception 'universities: %', r->'universities'; end if;
    if public.nz_owner_set_google_clients(tok, false, ios) <> jsonb_build_object('enabled', false, 'ios_client_id', ios) then raise exception 'switch off'; end if;
    if (select detail->>'by' from nazaha.events where type = 'google_sign_in_set' order by created_at desc limit 1) <> 'owner47@hu.edu.jo' then raise exception 'clients audit'; end if;

    -- 13. The owner's edit form and overview work for a Google university.
    r := public.nz_owner_update_institution(tok, a, p_name => 'جامعة فحص أ الجديدة');
    if r->>'login_method' <> 'google' or r->>'name' <> 'جامعة فحص أ الجديدة' then raise exception 'edit a Google university: %', r; end if;
    perform public.nz_owner_update_institution(tok, a, p_login_method => 'password');
    if public.nz_owner_update_institution(tok, a, p_login_method => 'google')->>'login_method' <> 'google' then raise exception 'method back to google'; end if;
    select u into e from jsonb_array_elements(public.nz_owner_overview(tok, null, null)->'institutions') u where u->>'code' = 'zz47a';
    if e->'google_domains' <> '["zz47a.edu.sa", "zz47a-med.example"]'::jsonb or (e->>'google_auto_enroll')::boolean is not true then raise exception 'overview: %', e; end if;

    -- 14. Clearing the domains ends Google sign-in for that university and nobody else.
    r := public.nz_owner_set_google_domains(tok, a, '{}');
    if r->>'login_method' <> 'password' or r->'google_domains' <> '[]'::jsonb then raise exception 'clear: %', r; end if;
    x := pg_temp.refusal(format('select public.nz_login_google(%L, %L)', '4470001@std.zz47a.edu.sa', 'zz47a.edu.sa'));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'after clearing: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_login_method => %L)', tok, a, 'google'));
    if x <> 'NZ_BAD_INPUT' then raise exception 'google without a Workspace domain: %', x; end if;
    if public.nz_login_google('4470021@zz47b.ac.ae', 'zz47b.ac.ae')->>'token' is null then raise exception 'B stopped with A'; end if;

    -- 15. Microsoft sign-in for HU goes through the shared part and answers as before.
    if public.nz_login_external('dr47@hu.edu.jo', '{}', hu.ms_tenant_ids[1])->'account'->>'role' <> 'proctor' then raise exception 'HU listed staff'; end if;
    r := public.nz_login_external('2647001@std.hu.edu.jo', '{"platform":"ios"}', hu.ms_tenant_ids[2], 'طالب');
    if (select (institution_id, university_number) is distinct from (hu.id, '2647001') from nazaha.accounts where id = (r->'account'->>'id')::uuid)
       or (select detail from nazaha.events where account_id = (r->'account'->>'id')::uuid and type = 'self_enrolled') is distinct from '{"via": "microsoft"}'::jsonb then
      raise exception 'HU self-enrol';
    end if;
    if pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L)', 'dr.new47@hu.edu.jo', '{}', hu.ms_tenant_ids[1])) <> 'NZ_STAFF_NOT_ADDED' then raise exception 'HU staff'; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (hu.id, 'admin', 'مدير', 'admin47@hu.edu.jo');
    if public.nz_panel_login_external('admin47@hu.edu.jo', hu.ms_tenant_ids[1])->'account'->>'role' <> 'admin' then raise exception 'HU panel'; end if;
    if pg_temp.refusal(format('select public.nz_panel_login_external(%L, %L)', 'dr47@hu.edu.jo', hu.ms_tenant_ids[1])) <> 'NZ_NOT_ADMIN' then raise exception 'HU panel staff'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;

drop function pg_temp.refusal(text);
select 'ok';
