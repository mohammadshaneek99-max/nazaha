-- One Microsoft button for every joined university: the tenant decides the university, the address
-- must be on that university's domain, and the owner edits universities. Everything is rolled back.

-- The error a statement is refused with, or NO_ERROR.
create function pg_temp.refusal(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  return 'NO_ERROR';
exception when others then return sqlerrm;
end $f$;

do $t$
declare
  hu nazaha.institutions; hu_t1 text; hu_t2 text;
  t_b text := 'bbbbbbbb-4444-4444-8444-bbbbbbbbbbbb'; t_b2 text := 'bbbbbbbb-5555-4555-8555-bbbbbbbbbbbb';
  t_none text := 'cccccccc-4444-4444-8444-cccccccccccc'; t_personal text := '9188040d-6c67-4c5b-b112-36a304b66dad';
  oid text := '44444444-1111-4111-8111-444444444444';
  tok text; b uuid; c uuid; acc uuid; adm_tok text; r jsonb; e jsonb; n int; x text;
begin
  begin
    select * into hu from nazaha.institutions where code = 'hu';
    hu_t1 := hu.ms_tenant_ids[1]; hu_t2 := hu.ms_tenant_ids[2];
    if hu.country <> 'JO' or hu_t2 is null then raise exception 'HU row: %', to_jsonb(hu); end if;

    -- HU signs in exactly as before: a listed account, either tenant, its Microsoft domain, auto-enrolment.
    insert into nazaha.accounts(institution_id, role, full_name, email) values (hu.id, 'student', 'طالب مسجّل', 'listed44@hu.edu.jo') returning id into acc;
    r := public.nz_login_external('Listed44@HU.edu.jo', '{"platform":"ios"}', upper(hu_t1), null);
    if (r->'account'->>'id')::uuid <> acc then raise exception 'HU listed account: %', r; end if;
    r := public.nz_login_external('listed44@hu.edu.jo', '{"platform":"ios"}', hu_t2, null);
    if (r->'account'->>'id')::uuid <> acc then raise exception 'HU second tenant'; end if;
    r := public.nz_login_external('2644001@std.hu.edu.jo', '{"platform":"ios"}', hu_t1, 'طالب جديد');
    select * into e from (select to_jsonb(a) from nazaha.accounts a where a.id = (r->'account'->>'id')::uuid) q;
    if e->>'institution_id' <> hu.id::text or e->>'role' <> 'student' or e->>'university_number' <> '2644001' then raise exception 'HU auto-enrol: %', e; end if;
    r := public.nz_login_external('2644002@' || hu.ms_domains[1], '{}', hu_t1, null);
    if (select institution_id from nazaha.accounts where id = (r->'account'->>'id')::uuid) <> hu.id then raise exception 'HU Microsoft domain'; end if;
    -- Staff are never created by signing in.
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', 'dr.name44@hu.edu.jo', '{}', hu_t1));
    if x <> 'NZ_STAFF_NOT_ADDED' then raise exception 'HU staff: %', x; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (hu.id, 'proctor', 'مراقب', 'dr.name44@hu.edu.jo');
    if public.nz_login_external('dr.name44@hu.edu.jo', '{}', hu_t1, null)->'account'->>'role' <> 'proctor' then raise exception 'HU listed staff'; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (hu.id, 'admin', 'مدير', 'admin44@hu.edu.jo');
    if public.nz_panel_login_external('admin44@hu.edu.jo', hu_t1)->'account'->>'role' <> 'admin' then raise exception 'HU panel'; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_external(%L, %L)', 'listed44@hu.edu.jo', hu_t1));
    if x <> 'NZ_NOT_ADMIN' then raise exception 'HU panel student: %', x; end if;

    -- The owner signs in through a joined tenant with an address on its domain, and nowhere else.
    insert into nazaha.platform_owners(email, full_name) values ('owner44@hu.edu.jo', 'مالك');
    x := pg_temp.refusal(format('select public.nz_owner_issue(%L, %L, %L, %L)', 'owner44@hu.edu.jo', 'web', t_none, oid));
    if x <> 'NZ_NOT_OWNER' then raise exception 'owner unknown tenant: %', x; end if;
    tok := public.nz_owner_issue('owner44@hu.edu.jo', 'web', hu_t1, oid)->>'owner_token';
    adm_tok := public.nz_panel_login_external('admin44@hu.edu.jo', hu_t1)->>'token';

    -- A second Microsoft university, added by the owner.
    b := (public.nz_owner_create_institution(p_token => tok, p_code => 'zz44b', p_name => 'جامعة ثانية',
           p_email_domain => 'ZZ44B.edu.sa ', p_ms_tenant => upper(t_b), p_auto_enroll => true, p_country => 'sa')->>'id')::uuid;
    if (select (country, email_domain, ms_tenant_ids, login_method) is distinct from ('SA', 'zz44b.edu.sa', array[t_b], 'microsoft')
        from nazaha.institutions where id = b) then raise exception 'create stored'; end if;
    r := public.nz_login_external('441000123@student.zz44b.edu.sa', '{"platform":"ios"}', t_b, 'طالبة');
    if (select institution_id from nazaha.accounts where id = (r->'account'->>'id')::uuid) <> b then raise exception 'B auto-enrol lands elsewhere'; end if;
    if not exists (select 1 from nazaha.events where account_id = (r->'account'->>'id')::uuid and type = 'self_enrolled') then raise exception 'B enrol event'; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', 'dr.x@zz44b.edu.sa', '{}', t_b));
    if x <> 'NZ_STAFF_NOT_ADDED' then raise exception 'B staff: %', x; end if;
    perform public.nz_owner_add_admin(tok, b, 'مدير الثانية', 'boss@zz44b.edu.sa');
    if public.nz_panel_login_external('boss@zz44b.edu.sa', t_b)->'account'->>'role' <> 'admin' then raise exception 'B panel'; end if;
    -- The call the released app makes (no country) still works.
    c := (public.nz_owner_create_institution(p_token => tok, p_code => 'zz44c', p_name => 'جامعة ثالثة',
           p_email_domain => 'zz44c.ac.ae', p_ms_tenant => '', p_auto_enroll => true)->>'id')::uuid;
    if (select (country, login_method, ms_tenant_ids) is distinct from (null, 'password', '{}'::text[])
        from nazaha.institutions where id = c) then raise exception 'create without country'; end if;

    -- Cross-tenant and cross-domain: an account of one university never enters another.
    n := (select count(*) from nazaha.accounts);
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '441000124@student.zz44b.edu.sa', '{}', hu_t1));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'B address in HU tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644003@std.hu.edu.jo', '{}', t_b));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'HU address in B tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', 'listed44@hu.edu.jo', '{}', t_b));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'HU account through B tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_external(%L, %L)', 'boss@zz44b.edu.sa', hu_t1));
    if x <> 'NZ_NOT_ADMIN' then raise exception 'B admin through HU tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_external(%L, %L)', 'admin44@hu.edu.jo', t_b));
    if x <> 'NZ_NOT_ADMIN' then raise exception 'HU admin through B tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_issue(%L, %L, %L, %L)', 'owner44@hu.edu.jo', 'web', t_b, oid));
    if x <> 'NZ_NOT_OWNER' then raise exception 'owner through B tenant: %', x; end if;

    -- A tenant or a domain nobody joined with; a guest of a joined tenant; a personal account.
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644004@std.hu.edu.jo', '{}', t_none));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'unjoined tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644004@std.nojoin44.edu.eg', '{}', t_none));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'unjoined university: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644004@gmail.com', '{}', hu_t1));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'guest of a joined tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644004@nothu.edu.jo', '{}', hu_t1));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'look-alike domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644004@outlook.com', '{}', t_personal));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'personal account: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_panel_login_external(%L, %L)', 'boss@zz44b.edu.sa', t_none));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'panel unjoined tenant: %', x; end if;
    -- A password-only university has no tenant, so its addresses cannot come in through Microsoft.
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '2644005@zz44c.ac.ae', '{}', t_none));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'password university: %', x; end if;
    if (select count(*) from nazaha.accounts) <> n then raise exception 'a refused sign-in created an account'; end if;

    -- No two universities share a tenant or a domain, through the owner functions or a direct write.
    x := pg_temp.refusal(format('select public.nz_owner_create_institution(%L, %L, %L, %L, %L)', tok, 'zz44d', 'جامعة رابعة', 'zz44d.edu.eg', t_b));
    if x <> 'NZ_TENANT_TAKEN' then raise exception 'shared tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_create_institution(%L, %L, %L, %L)', tok, 'zz44d', 'جامعة رابعة', 'zz44b.edu.sa'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'shared domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_create_institution(%L, %L, %L, %L)', tok, 'zz44d', 'جامعة رابعة', 'med.zz44b.edu.sa'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'subdomain of another: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_email_domain => %L)', tok, c, 'hu.edu.jo'));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'update to HU domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_ms_domains => %L)', tok, c, array[hu.ms_domains[1]]));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'update to HU Microsoft domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_ms_tenants => %L)', tok, c, array[t_b2, hu_t2]));
    if x <> 'NZ_TENANT_TAKEN' then raise exception 'update to HU tenant: %', x; end if;
    x := pg_temp.refusal(format('update nazaha.institutions set ms_tenant_ids = %L where id = %L', array[hu_t1], c));
    if x <> 'NZ_TENANT_TAKEN' then raise exception 'direct tenant write: %', x; end if;
    x := pg_temp.refusal(format('update nazaha.institutions set ms_domains = %L where id = %L', array['std.zz44b.edu.sa'], c));
    if x <> 'NZ_DOMAIN_TAKEN' then raise exception 'direct domain write: %', x; end if;
    x := pg_temp.refusal(format('insert into nazaha.institutions(code, name, email_domain) values (%L, %L, %L)', 'zz44e', 'جامعة', 'edu.sa'));
    if x <> 'NZ_BAD_INPUT' then raise exception 'shared suffix: %', x; end if;
    x := pg_temp.refusal(format('update nazaha.institutions set ms_domains = %L where id = %L', array['onmicrosoft.com'], c));
    if x <> 'NZ_BAD_INPUT' then raise exception 'bare onmicrosoft.com: %', x; end if;
    x := pg_temp.refusal(format('update nazaha.institutions set ms_tenant_ids = %L where id = %L', array[t_personal], c));
    if x <> 'NZ_BAD_INPUT' then raise exception 'personal tenant: %', x; end if;
    x := pg_temp.refusal(format('update nazaha.institutions set ms_tenant_ids = %L where id = %L', array[upper(t_b2)], c));
    if x <> 'NZ_BAD_INPUT' then raise exception 'uppercase tenant: %', x; end if;

    -- Editing is for the owner only.
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_name => %L)', 'bad', c, 'اسم جديد'));
    if x <> 'NZ_FORBIDDEN' then raise exception 'update without owner: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_name => %L)', adm_tok, c, 'اسم جديد'));
    if x <> 'NZ_FORBIDDEN' then raise exception 'update by an admin: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_check_domain(%L, %L)', adm_tok, 'zz44c.ac.ae'));
    if x <> 'NZ_FORBIDDEN' then raise exception 'check by an admin: %', x; end if;
    if has_function_privilege('anon', 'public.nz_login_external(text,jsonb,text,text)', 'execute')
       or has_function_privilege('anon', 'public.nz_panel_login_external(text,text,jsonb)', 'execute')
       or has_function_privilege('anon', 'public.nz_owner_issue(text,text,text,text)', 'execute')
       or has_function_privilege('anon', 'nazaha.ms_institution(text,text)', 'execute')
       or has_function_privilege('anon', 'nazaha.ms_refusal(text,text,text)', 'execute') then
      raise exception 'a server-only function is open to clients';
    end if;

    -- Validation of an edit.
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_country => %L)', tok, c, 'US'));
    if x <> 'NZ_BAD_INPUT' then raise exception 'country: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_name => %L)', tok, c, 'ا'));
    if x <> 'NZ_BAD_INPUT' then raise exception 'name: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_login_method => %L)', tok, c, 'google'));
    if x <> 'NZ_BAD_INPUT' then raise exception 'method: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_email_domain => %L)', tok, c, 'not a domain'));
    if x <> 'NZ_BAD_INPUT' then raise exception 'domain: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_ms_tenants => %L)', tok, c, array['1234']));
    if x <> 'NZ_BAD_INPUT' then raise exception 'tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_login_method => %L)', tok, c, 'microsoft'));
    if x <> 'NZ_MS_INCOMPLETE' then raise exception 'microsoft without a tenant: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_name => %L)', tok, gen_random_uuid(), 'اسم جديد'));
    if x <> 'NZ_NOT_FOUND' then raise exception 'missing university: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_owner_update_institution(%L, %L, p_name => %L)', tok,
           (select id from nazaha.institutions where code = 'demo'), 'اسم جديد'));
    if x <> 'NZ_DEMO_READONLY' then raise exception 'demo: %', x; end if;
    if exists (select 1 from nazaha.events where type = 'institution_updated' and detail->>'institution' = c::text) then
      raise exception 'a refused edit left an audit row';
    end if;

    -- A full edit turns the third university into a Microsoft one; untouched fields stay.
    r := public.nz_owner_update_institution(tok, c, p_country => ' ae ', p_ms_domains => array[' ZZ44C.onmicrosoft.com', 'zz44c.onmicrosoft.com', ''],
           p_ms_tenants => array[upper(t_b2)], p_login_method => 'microsoft', p_auto_enroll => false);
    if r <> jsonb_build_object('id', c, 'code', 'zz44c', 'name', 'جامعة ثالثة', 'country', 'AE', 'email_domain', 'zz44c.ac.ae',
         'ms_domains', jsonb_build_array('zz44c.onmicrosoft.com'), 'ms_tenant_ids', jsonb_build_array(t_b2),
         'login_method', 'microsoft', 'auto_enroll', false) then raise exception 'edit result: %', r; end if;
    select detail into e from nazaha.events where type = 'institution_updated' and detail->>'institution' = c::text;
    if e->>'by' <> 'owner44@hu.edu.jo' or e->'changed'->'country' <> '[null, "AE"]'::jsonb or e->'changed'->'login_method' <> '["password", "microsoft"]'::jsonb
       or e->'changed' ? 'name' or (select source from nazaha.events where type = 'institution_updated' and detail->>'institution' = c::text) <> 'owner' then
      raise exception 'audit: %', e;
    end if;
    -- Saving the same values again changes nothing and writes nothing.
    perform public.nz_owner_update_institution(tok, c, p_country => 'AE', p_login_method => 'microsoft');
    if (select count(*) from nazaha.events where type = 'institution_updated' and detail->>'institution' = c::text) <> 1 then raise exception 'empty edit audited'; end if;
    -- Auto-enrolment is off there: a listed student enters, an unlisted one does not.
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', '20240001@zz44c.ac.ae', '{}', t_b2));
    if x <> 'NZ_NOT_ENROLLED' then raise exception 'C unlisted: %', x; end if;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (c, 'student', 'طالب', 's1@zz44c.onmicrosoft.com') returning id into acc;
    if (public.nz_login_external('s1@zz44c.onmicrosoft.com', '{}', t_b2, null)->'account'->>'id')::uuid <> acc then raise exception 'C listed'; end if;
    -- Removing the tenant closes the door again; the lists can be cleared once the method is password.
    r := public.nz_owner_update_institution(tok, c, p_ms_tenants => '{}', p_ms_domains => '{}', p_login_method => 'password', p_email_domain => '');
    if r->'ms_tenant_ids' <> '[]'::jsonb or r->'ms_domains' <> '[]'::jsonb or r->>'email_domain' is not null then raise exception 'clear: %', r; end if;
    x := pg_temp.refusal(format('select public.nz_login_external(%L, %L, %L, null)', 's1@zz44c.onmicrosoft.com', '{}', t_b2));
    if x <> 'NZ_UNIVERSITY_NOT_JOINED' then raise exception 'after removing the tenant: %', x; end if;
    -- A released tenant and domain can be taken by another university.
    perform public.nz_owner_update_institution(tok, b, p_ms_tenants => array[t_b, t_b2], p_ms_domains => array['zz44c.onmicrosoft.com']);
    r := public.nz_login_external('441000125@student.zz44b.edu.sa', '{}', t_b2, null);
    if (select institution_id from nazaha.accounts where id = (r->'account'->>'id')::uuid) <> b then raise exception 'B second tenant'; end if;

    -- What the panel reads back.
    select q into e from jsonb_array_elements(public.nz_owner_overview(tok)->'institutions') q where q->>'code' = 'zz44b';
    if e->>'country' <> 'SA' or e->>'login_method' <> 'microsoft' or e->'ms_tenant_ids' <> jsonb_build_array(t_b, t_b2)
       or e->'ms_domains' <> '["zz44c.onmicrosoft.com"]'::jsonb or e->>'email_domain' <> 'zz44b.edu.sa' or (e->>'auto_enroll')::boolean is not true then
      raise exception 'overview: %', e;
    end if;
    r := public.nz_owner_check_domain(tok, ' Student.ZZ44B.edu.sa ');
    if (r->>'valid')::boolean is not true or r->'taken_by'->>'code' <> 'zz44b' then raise exception 'check taken: %', r; end if;
    if public.nz_owner_check_domain(tok, 'edu.sa') <> '{"domain": "edu.sa", "valid": false}'::jsonb then raise exception 'check shared suffix'; end if;
    select domain into x from nazaha.university_domains u
    where not exists (select 1 from nazaha.institutions i where nazaha.owns_mail_domain(i, u.domain)) order by domain limit 1;
    r := public.nz_owner_check_domain(tok, 'std.' || x);
    if r->'taken_by' <> 'null'::jsonb or r->'listed'->>'name' is null or r->'listed'->>'country' not in ('JO', 'SA', 'AE', 'EG') then raise exception 'check listed: %', r; end if;

    -- The sign-in route and the public config still answer as the released app expects.
    r := public.nz_login_route('2644009@std.hu.edu.jo');
    if r->>'status' <> 'joined' or r->>'institution' <> 'hu' or r->>'method' <> 'microsoft' or r->>'tenant' <> hu_t1 then raise exception 'route: %', r; end if;
    if not (public.nz_app_config()->'microsoft' ?& array['enabled', 'client_id']) then raise exception 'config'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;

drop function pg_temp.refusal(text);
select 'ok';
