-- 020: سجل أخطاء الدخول بينمسح لحاله بعد 14 يوم (زي ما بتحكي سياسة الخصوصية).
create or replace function public.nz_client_log(p_kind text, p_detail jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_kind is null or p_kind !~ '^[a-z0-9_]{1,40}$' then return; end if;
  if (select count(*) from nazaha.client_logs where at > now() - interval '1 hour') >= 300 then return; end if;
  delete from nazaha.client_logs where at < now() - interval '14 days';
  insert into nazaha.client_logs(kind, detail) values (p_kind, nazaha.clip_detail(p_detail));
end $$;
