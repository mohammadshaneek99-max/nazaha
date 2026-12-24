-- Undoes 054_push.sql: no push is queued or sent, and alerts reach a proctor only through his running
-- app, as before. Registered tokens and anything still queued are dropped with the tables.
-- Remove the database webhook and the scheduled call of nz-push first (supabase/functions/nz-push/README.md).

drop trigger push_alert on nazaha.session_students;
drop trigger push_signed_out on nazaha.auth_sessions;
drop function public.nz_push_done(bigint[], text[]);
drop function public.nz_push_claim(integer);
drop function public.nz_push_seen(text, timestamptz);
drop function public.nz_push_unregister(text);
drop function public.nz_push_register(text, text, text, text, text);
drop function nazaha.tg_push_signed_out();
drop function nazaha.tg_push_alert();
drop function nazaha.push_alert_id(uuid, uuid);
drop table nazaha.push_outbox;
drop table nazaha.push_derived;
drop table nazaha.push_tokens;
