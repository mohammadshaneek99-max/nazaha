-- 018: client sign-in error log (code and message only, no personal data).
create table if not exists nazaha.client_logs (
  id bigint generated always as identity primary key,
  kind text not null,
  detail jsonb not null default '{}'::jsonb,
  at timestamptz not null default now()
);
alter table nazaha.client_logs enable row level security;
revoke all on nazaha.client_logs from public, anon, authenticated;
create index if not exists client_logs_at_idx on nazaha.client_logs (at desc);

create or replace function public.nz_client_log(p_kind text, p_detail jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_kind is null or p_kind !~ '^[a-z0-9_]{1,40}$' then return; end if;
  -- 300 rows/hour cap; rows older than 14 days are deleted.
  if (select count(*) from nazaha.client_logs where at > now() - interval '1 hour') >= 300 then return; end if;
  delete from nazaha.client_logs where at < now() - interval '14 days';
  insert into nazaha.client_logs(kind, detail) values (p_kind, nazaha.clip_detail(p_detail));
end $$;
revoke all on function public.nz_client_log(text, jsonb) from public, anon, authenticated;
grant execute on function public.nz_client_log(text, jsonb) to anon, authenticated, service_role;
