-- 019: نتائج الفحص الكامل (18 كانون الأول):
--  * كل نص بيدخل من المراقب أو الطالب إله حد أقصى (اسم المادة/القاعة، المقعد، تفاصيل الأحداث) عبر triggers،
--    فما في دالة بتقدر تنسى الحد.
--  * المراقب ما بيقدر يفتح أكثر من 10 جلسات مفتوحة بنفس الوقت.
--  * تخمين رمز الانضمام للجلسة صار عليه حد محاولات.
--  * حذف الحساب ممنوع والطالب ممسوح بجلسة شغّالة أو قيد التحضير (كان ممنوع بس والامتحان جاري).

create or replace function nazaha.tg_clip_event() returns trigger language plpgsql set search_path = '' as $$
begin
  new.detail := nazaha.clip_detail(new.detail);
  new.type := left(new.type, 60);
  return new;
end $$;
create or replace trigger clip_event before insert on nazaha.events for each row execute function nazaha.tg_clip_event();

create or replace function nazaha.tg_clip_session() returns trigger language plpgsql set search_path = '' as $$
begin
  new.course_name := left(new.course_name, 120);
  new.hall_name := left(new.hall_name, 120);
  if tg_op = 'INSERT' and new.opened_by is not null and
     (select count(*) from nazaha.sessions where opened_by = new.opened_by and status <> 'ended') >= 10 then
    raise exception 'NZ_TOO_MANY_SESSIONS' using errcode = '54000';
  end if;
  return new;
end $$;
create or replace trigger clip_session before insert or update of course_name, hall_name on nazaha.sessions
  for each row execute function nazaha.tg_clip_session();

create or replace function nazaha.tg_clip_seat() returns trigger language plpgsql set search_path = '' as $$
begin
  new.seat := left(new.seat, 20);
  return new;
end $$;
create or replace trigger clip_seat before insert or update of seat on nazaha.session_students
  for each row execute function nazaha.tg_clip_seat();

revoke all on function nazaha.tg_clip_event(), nazaha.tg_clip_session(), nazaha.tg_clip_seat() from public, anon, authenticated;

create or replace function public.nz_session_join(p_token text, p_join_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_id uuid; v_key text;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  v_key := 'join:' || c.account_id::text;
  perform nazaha.rate_check(v_key);
  select id into v_id from nazaha.sessions
  where join_code = trim(p_join_code) and status <> 'ended' and institution_id = c.institution_id;
  if v_id is null then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_NOT_FOUND');
  end if;
  insert into nazaha.session_proctors(session_id, account_id) values (v_id, c.account_id) on conflict do nothing;
  insert into nazaha.events(session_id, actor_id, type, source) values (v_id, c.account_id, 'proctor_joined', 'proctor');
  return jsonb_build_object('id', v_id);
end $$;
revoke all on function public.nz_session_join(text, text) from public;
grant execute on function public.nz_session_join(text, text) to anon, authenticated, service_role;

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
  update nazaha.accounts set password_hash = null, deleted_at = now(), active = false, updated_at = now()
    where id = c.account_id;
  update nazaha.devices set revoked_at = now(), revoked_reason = 'account_deleted', qr_secret = encode(extensions.gen_random_bytes(32),'hex')
    where account_id = c.account_id and revoked_at is null;
  update nazaha.auth_sessions set revoked_at = now() where account_id = c.account_id and revoked_at is null;
  insert into nazaha.events(account_id, actor_id, type, source) values (c.account_id, c.account_id, 'account_deleted', 'system');
end $$;
