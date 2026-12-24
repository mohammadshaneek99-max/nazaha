-- Undoes 047_google_login.sql: Google sign-in is removed, and Microsoft sign-in, the sign-in route, the
-- app config and the owner's edit and overview return to their text of before. A university that
-- signed in with Google goes back to the Nazaha password. The audit events stay.

drop function public.nz_owner_set_google_clients(text, boolean, text, text);
drop function public.nz_owner_set_google_domains(text, uuid, text[], boolean);
drop function public.nz_id_token_once(text);
drop table nazaha.id_tokens_used;
drop function public.nz_panel_login_google(text, text, jsonb);
drop function public.nz_login_google(text, text, jsonb, text);
delete from nazaha.app_config where key = 'google';

create function pg_temp.nz_edit(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_from in d) = 0 then raise exception 'EDIT_MISS % : %', p_fn, left(p_from, 60); end if;
  if position(p_from in d) <> length(d) - position(reverse(p_from) in reverse(d)) - length(p_from) + 2 then
    raise exception 'EDIT_AMBIGUOUS % : %', p_fn, left(p_from, 60);
  end if;
  execute replace(d, p_from, p_to);
end $f$;

do $m$
begin
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$'ms_domains', i.ms_domains, 'google_domains', i.google_domains, 'google_auto_enroll', i.google_auto_enroll,$a$,
    $b$'ms_domains', i.ms_domains,$b$);
  perform pg_temp.nz_edit('public.nz_owner_update_institution(text,uuid,text,text,text,text[],text[],text,boolean)',
    $a$or n.login_method not in ('microsoft', 'password', 'google')
     or (n.login_method = 'google' and n.google_domains = '{}') then$a$,
    $b$or n.login_method not in ('microsoft', 'password') then$b$);
  perform pg_temp.nz_edit('public.nz_app_config()',
    $a$    'google', coalesce((select value from nazaha.app_config where key = 'google'), jsonb_build_object('enabled', false)),
    'demo_button', coalesce($a$,
    $b$    'demo_button', coalesce($b$);
  perform pg_temp.nz_edit('public.nz_login_route(text)',
    $a$  where v_domain = any(ms_domains)
     or v_domain = any(google_domains)
     or v_domain = lower(email_domain)$a$,
    $b$  where v_domain = any(ms_domains)
     or v_domain = lower(email_domain)$b$);
  perform pg_temp.nz_edit('public.nz_panel_login_external(text,text,jsonb)',
    $a$declare i nazaha.institutions; v_email$a$,
    $b$declare i nazaha.institutions; a nazaha.accounts; v_email$b$);
  perform pg_temp.nz_edit('public.nz_panel_login_external(text,text,jsonb)',
    $a$  return nazaha.external_panel_login(i, v_email, p_device);
end$a$,
    $b$  select * into a from nazaha.accounts
  where institution_id = i.id and lower(email) = v_email and role in ('admin','dean') and active and deleted_at is null;
  if not found then raise exception 'NZ_NOT_ADMIN' using errcode = '28000'; end if;
  return nazaha.issue_login(a.id, coalesce(p_device, '{}'::jsonb));
end$b$);
  perform pg_temp.nz_edit('public.nz_login_external(text,jsonb,text,text)',
    $a$  i nazaha.institutions;
  v_email text := lower(trim(coalesce(p_email, '')));
begin$a$,
    $b$  i nazaha.institutions;
  a nazaha.accounts;
  v_email text := lower(trim(coalesce(p_email, '')));
  v_local text := split_part(v_email, '@', 1);
  v_domain text := split_part(v_email, '@', 2);
  v_num text;
  v_name text := left(nullif(trim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')), ''), 120);
begin$b$);
  perform pg_temp.nz_edit('public.nz_login_external(text,jsonb,text,text)',
    $a$  return nazaha.external_login(i, v_email, p_device, p_name, i.ms_auto_enroll, 'microsoft');
end$a$,
    $b$
  select * into a from nazaha.accounts where institution_id = i.id and lower(email) = v_email limit 1;
  if found then
    if a.deleted_at is not null and i.ms_auto_enroll and a.role = 'student' then
      -- Self-deleted account signing in again: reactivate it.
      update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = a.id;
    elsif a.deleted_at is not null or not a.active then
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
    return nazaha.issue_login(a.id, p_device);
  end if;

  if not i.ms_auto_enroll then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;
  -- Student heuristic: numeric local part, or a std./student./students. domain.
  if not (v_local ~ '^\d{4,12}$' or v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    raise exception 'NZ_STAFF_NOT_ADDED' using errcode = '28000';
  end if;

  -- Link to an imported roster row by student number instead of creating a duplicate.
  if v_local ~ '^\d{4,12}$' and (v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    v_num := v_local;
    select * into a from nazaha.accounts where institution_id = i.id and university_number = v_num;
    if found then
      if a.role = 'student' and a.email is null and a.active and a.deleted_at is null then
        update nazaha.accounts set email = v_email, updated_at = now() where id = a.id;
        return nazaha.issue_login(a.id, p_device);
      end if;
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
  end if;

  insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
  values (i.id, 'student', v_num, coalesce(v_name, v_local), v_email)
  returning * into a;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (a.id, a.id, 'self_enrolled', jsonb_build_object('via', 'microsoft'), 'system');
  return nazaha.issue_login(a.id, p_device);
end$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

drop function nazaha.external_panel_login(nazaha.institutions, text, jsonb);
drop function nazaha.external_login(nazaha.institutions, text, jsonb, text, boolean, text);
drop function nazaha.google_refusal(text, text);
drop function nazaha.google_institution(text, text);
drop trigger institution_google on nazaha.institutions;
drop function nazaha.tg_institution_google();
drop function nazaha.owns_google_address(nazaha.institutions, text);

update nazaha.institutions set login_method = 'password' where login_method = 'google';
do $m$
declare v_methods text[];
begin
  select array_agg(distinct m[1]) into v_methods
  from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''', 'g') m
  where c.conrelid = 'nazaha.institutions'::regclass and c.conname = 'institutions_login_method_check';
  alter table nazaha.institutions drop constraint institutions_login_method_check;
  execute format('alter table nazaha.institutions add constraint institutions_login_method_check check (login_method in (%s))',
                 (select string_agg(quote_literal(x), ', ') from unnest(array_remove(v_methods, 'google')) x));
end $m$;

alter table nazaha.institutions drop column google_domains, drop column google_auto_enroll;
