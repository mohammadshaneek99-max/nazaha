-- Undoes 053_account_deletion.sql: deleting an account goes back to disabling it, and the three sign-in
-- paths and the students file reopen a deleted student as before.
-- What 053 already erased (addresses, phones, sessions, sign-in log) does not come back.
-- Refused while a student who deleted the account has enrolled again: two rows then share a number,
-- and the old constraint cannot hold them. Merge or erase those rows first.

do $c$
begin
  if exists (select 1 from nazaha.accounts where university_number is not null
             group by institution_id, university_number having count(*) > 1) then
    raise exception 'ROLLBACK_BLOCKED: a deleted account and a new one share a student number';
  end if;
end $c$;

drop index nazaha.accounts_number_uq;
alter table nazaha.accounts
  add constraint accounts_institution_id_university_number_key unique (institution_id, university_number);

create or replace function public.nz_delete_account(p_token text)
returns void language plpgsql security definer set search_path = '' as $function$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token);
  perform nazaha.expire_sessions();
  if exists (select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
             where ss.account_id = c.account_id and ss.state not in ('finished','no_device')
               and ((s.status = 'running' and s.ends_at > now()) or s.status = 'preparing')) then
    raise exception 'NZ_IN_EXAM' using errcode = '55000';
  end if;
  update nazaha.accounts set password_hash = null, deleted_at = now(), active = false, updated_at = now()
    where id = c.account_id;
  update nazaha.devices set revoked_at = now(), revoked_reason = 'account_deleted', qr_secret = encode(extensions.gen_random_bytes(32),'hex')
    where account_id = c.account_id and revoked_at is null;
  update nazaha.devices set model = null, app_version = null where account_id = c.account_id;
  delete from nazaha.medical_exceptions where account_id = c.account_id;
  update nazaha.auth_sessions set revoked_at = now() where account_id = c.account_id and revoked_at is null;
  insert into nazaha.events(account_id, actor_id, type, source) values (c.account_id, c.account_id, 'account_deleted', 'system');
end $function$;

drop function nazaha.erase_identity(uuid);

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
  perform pg_temp.nz_edit('nazaha.external_login(nazaha.institutions,text,jsonb,text,boolean,text)',
    $a$  if found then
    if a.deleted_at is not null or not a.active then$a$,
    $b$  if found then
    if a.deleted_at is not null and p_auto_enroll and a.role = 'student' then
      update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = a.id;
    elsif a.deleted_at is not null or not a.active then$b$);
  perform pg_temp.nz_edit('nazaha.external_login(nazaha.institutions,text,jsonb,text,boolean,text)',
    $a$where institution_id = i.id and university_number = v_num and deleted_at is null;$a$,
    $b$where institution_id = i.id and university_number = v_num;$b$);

  perform pg_temp.nz_edit('nazaha.email_code_plan(text)',
    $a$      return;
    elsif a.deleted_at is null and a.active then$a$,
    $b$      return;
    elsif a.deleted_at is not null and i.ms_auto_enroll then
      action := 'reactivate';
    elsif a.deleted_at is null and a.active then$b$);
  perform pg_temp.nz_edit('nazaha.email_code_plan(text)',
    $a$where x.institution_id = i.id and x.university_number = v_local and x.deleted_at is null;$a$,
    $b$where x.institution_id = i.id and x.university_number = v_local;$b$);
  perform pg_temp.nz_edit('public.nz_email_code_verify(text,text,jsonb)',
    $a$  if p.action = 'link' then$a$,
    $b$  if p.action = 'reactivate' then
    update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = p.account_id;
  elsif p.action = 'link' then$b$);

  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$where institution_id = c.institution_id and university_number = v_num and deleted_at is null) then$a$,
    $b$where institution_id = c.institution_id and university_number = v_num) then$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$    on conflict (institution_id, university_number) where deleted_at is null do update set$a$,
    $b$    on conflict (institution_id, university_number) do update set$b$);
  perform pg_temp.nz_edit('public.nz_admin_import_students(text,jsonb)',
    $a$      email = coalesce(excluded.email, nazaha.accounts.email),
$a$,
    $b$      email = coalesce(excluded.email, nazaha.accounts.email),
      -- A student who deleted the account and is still on the university's list can start again.
      active = nazaha.accounts.active or nazaha.accounts.deleted_at is not null,
      deleted_at = null,
$b$);

  perform pg_temp.nz_edit('nazaha.bootstrap_institution(text,text,text,text,text,text,text)',
    $a$  on conflict (institution_id, university_number) where deleted_at is null do update$a$,
    $b$  on conflict (institution_id, university_number) do update$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);
