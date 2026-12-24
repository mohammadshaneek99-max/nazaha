-- Removes what 046_email_code_login.sql added. No existing function was changed by it.
drop function if exists public.nz_email_code_verify(text, text, jsonb);
drop function if exists public.nz_email_code_request(text, text);
drop function if exists nazaha.email_code_plan(text);
drop function if exists nazaha.email_hash(text);
drop table if exists nazaha.email_codes;
delete from nazaha.login_attempts where key like 'ecreq:%' or key like 'ecode:%';

-- A university that signed in by emailed code goes back to activation codes and passwords.
update nazaha.institutions set login_method = 'password' where login_method = 'email_code';
alter table nazaha.institutions drop constraint institutions_login_method_check;
alter table nazaha.institutions add constraint institutions_login_method_check
  check (login_method in ('microsoft', 'password'));
