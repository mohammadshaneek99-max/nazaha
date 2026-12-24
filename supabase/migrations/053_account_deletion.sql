-- Deleting an account deletes the sign-in identity for good, and no later sign-in brings the old
-- account back. Before this the row kept its address, and a Microsoft, Google or email-code sign-in
-- (or a new students file) cleared deleted_at, so "delete" was a pause.
--
-- The row is two things. The sign-in identity (address, password and code hashes, 2FA secret, phones,
-- sessions, sign-in log, medical note) is the student's and is removed. The exam record (name, number,
-- faculty, past sessions, violations, appeals, evidence) is the university's and stays, marked deleted
-- by deleted_at. A student who enrolled himself and never sat an exam leaves no record at all.
-- A later sign-in by the same person is a new account under the normal enrolment rules, so a student
-- number is unique among live accounts only.
-- Edits are written as edits so they apply on 039+040..052 alike; the helper lives in pg_temp.
-- Rollback: supabase/rollback/053_account_deletion.sql

alter table nazaha.accounts drop constraint accounts_institution_id_university_number_key;
create unique index accounts_number_uq on nazaha.accounts (institution_id, university_number)
  where deleted_at is null;

-- Removes everything an account signs in with. Returns true when the whole row went.
create function nazaha.erase_identity(p_account uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  a nazaha.accounts;
  v_code text;
  v_gone boolean;
begin
  select * into a from nazaha.accounts where id = p_account for update;
  if not found then return false; end if;
  select lower(code) into v_code from nazaha.institutions where id = a.institution_id;

  v_gone := a.role = 'student'
    and exists (select 1 from nazaha.events where account_id = a.id and type = 'self_enrolled')
    and not exists (select 1 from nazaha.session_students where account_id = a.id)
    and not exists (select 1 from nazaha.appeals where account_id = a.id);

  -- auth_sessions go with their device; the second delete takes the ones that never had one.
  delete from nazaha.devices where account_id = a.id;
  delete from nazaha.auth_sessions where account_id = a.id;
  delete from nazaha.admin_totp where account_id = a.id;
  delete from nazaha.medical_exceptions where account_id = a.id;
  delete from nazaha.events
  where account_id = a.id and session_id is null
    and type in ('login', 'self_enrolled', 'new_phone', 'device_revoked');
  delete from nazaha.login_attempts
  where key in (v_code || ':' || lower(a.university_number), 'act:' || v_code || ':' || lower(a.university_number),
                v_code || ':' || lower(a.email), 'act:' || v_code || ':' || lower(a.email),
                'ecode:' || nazaha.email_hash(lower(a.email)));
  delete from nazaha.email_codes where email_hash = nazaha.email_hash(lower(a.email));

  if v_gone then
    delete from nazaha.accounts where id = a.id;
    return true;
  end if;
  -- A staff address stays: it is the university's staff list, and only an admin can restore the row.
  update nazaha.accounts set
    email = case when role = 'student' then null else email end,
    password_hash = null, verify_code_hash = null, verify_code_expires_at = null,
    active = false, deleted_at = coalesce(deleted_at, now()), updated_at = now()
  where id = a.id;
  return false;
end $$;
revoke all on function nazaha.erase_identity(uuid) from public, anon, authenticated;

create or replace function public.nz_delete_account(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token);
  perform nazaha.expire_sessions();
  if exists (select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
             where ss.account_id = c.account_id and ss.state not in ('finished','no_device')
               and ((s.status = 'running' and s.ends_at > now()) or s.status = 'preparing')) then
    raise exception 'NZ_IN_EXAM' using errcode = '55000';
  end if;
  if not nazaha.erase_identity(c.account_id) then
    insert into nazaha.events(account_id, actor_id, type, source)
    values (c.account_id, c.account_id, 'account_deleted', 'system');
  end if;
end $$;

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
  -- Microsoft and Google sign-in.
  perform pg_temp.nz_edit('nazaha.external_login(nazaha.institutions,text,jsonb,text,boolean,text)',
    $a$    if a.deleted_at is not null and p_auto_enroll and a.role = 'student' then
      update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = a.id;
    elsif a.deleted_at is not null or not a.active then$a$,
    $b$    if a.deleted_at is not null or not a.active then$b$);
  perform pg_temp.nz_edit('nazaha.external_login(nazaha.institutions,text,jsonb,text,boolean,text)',
    $a$where institution_id = i.id and university_number = v_num;$a$,
    $b$where institution_id = i.id and university_number = v_num and deleted_at is null;$b$);

  -- Email-code sign-in.
  perform pg_temp.nz_edit('nazaha.email_code_plan(text)',
    $a$    elsif a.deleted_at is not null and i.ms_auto_enroll then
      action := 'reactivate';
$a$, '');
  perform pg_temp.nz_edit('nazaha.email_code_plan(text)',
    $a$where x.institution_id = i.id and x.university_number = v_local;$a$,
    $b$where x.institution_id = i.id and x.university_number = v_local and x.deleted_at is null;$b$);
  perform pg_temp.nz_edit('public.nz_email_code_verify(text,text,jsonb)',
    $a$  if p.action = 'reactivate' then
    update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = p.account_id;
  elsif p.action = 'link' then$a$,
    $b$  if p.action = 'link' then$b$);

  -- A students file adds a fresh row for a number whose account was deleted; it never reopens the old one.
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$where institution_id = c.institution_id and university_number = v_num) then$a$,
    $b$where institution_id = c.institution_id and university_number = v_num and deleted_at is null) then$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$    on conflict (institution_id, university_number) do update set$a$,
    $b$    on conflict (institution_id, university_number) where deleted_at is null do update set$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$      -- A student who deleted the account and is still on the university's list can start again.
      active = nazaha.accounts.active or nazaha.accounts.deleted_at is not null,
      deleted_at = null,
$a$, '');

  perform pg_temp.nz_edit('nazaha.bootstrap_institution(text,text,text,text,text,text,text)',
    $a$  on conflict (institution_id, university_number) do update$a$,
    $b$  on conflict (institution_id, university_number) where deleted_at is null do update$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

-- Accounts deleted under the old rule still hold their address and phones.
select nazaha.erase_identity(id) from nazaha.accounts where deleted_at is not null and role = 'student';
