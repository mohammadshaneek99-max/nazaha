-- 049: billing a finance office can check.
-- A student is billed once per billing period if a phone was checked in for them to at least one exam
-- that was started, outside security test mode and not marked unbilled by the owner.
-- Periods are fixed per university (calendar month, or a semester with stated dates), an invoice can be
-- previewed before it is issued, every later step is reversible with a reason, and all arithmetic
-- happens here: the panel receives amounts as formatted text.
-- Rollback: supabase/rollback/049_billing.sql

-- ================================================================ currencies and money

-- The currencies an invoice may use and how many decimals each has.
create or replace function nazaha.currency_decimals(p_currency text) returns integer
language sql immutable set search_path = '' as $$
  select case p_currency when 'JOD' then 3 when 'SAR' then 2 when 'AED' then 2 when 'EGP' then 2 when 'USD' then 2 end
$$;

create or replace function nazaha.money_text(p_amount numeric, p_decimals integer) returns text
language sql immutable set search_path = '' as $$
  select to_char(round(p_amount, p_decimals), 'FM999,999,999,990' || case when p_decimals > 0 then '.' || repeat('0', p_decimals) else '' end)
$$;

-- A per-student price may be finer than the currency's smallest unit, so it keeps the decimals it was typed with.
create or replace function nazaha.price_text(p_price numeric, p_currency text) returns text
language sql immutable set search_path = '' as $$
  select nazaha.money_text(p_price, greatest(nazaha.currency_decimals(p_currency), scale(trim_scale(p_price))))
$$;

-- Money typed by a person: digits with an optional decimal part, nothing else. Never rounded silently.
create or replace function nazaha.parse_money(p_text text, p_max_decimals integer) returns numeric
language plpgsql immutable set search_path = '' as $$
declare v text := translate(trim(coalesce(p_text, '')), '٠١٢٣٤٥٦٧٨٩٫', '0123456789.');
begin
  if v !~ ('^[0-9]{1,9}(\.[0-9]{1,' || p_max_decimals || '})?$') then
    raise exception 'NZ_BAD_PRICE' using errcode = '22023';
  end if;
  return v::numeric;
end $$;

create or replace function nazaha.required_reason(p_reason text) returns text
language plpgsql immutable set search_path = '' as $$
declare v text := trim(coalesce(p_reason, ''));
begin
  if length(v) < 3 then raise exception 'NZ_REASON_REQUIRED' using errcode = '22023'; end if;
  return left(v, 300);
end $$;

create or replace function nazaha.billing_event(p_type text, p_by text, p_detail jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into nazaha.events(type, detail, source) values (p_type, p_detail || jsonb_build_object('by', p_by), 'owner')
$$;

alter table nazaha.institutions alter column bill_flat type numeric(12,3);
alter table nazaha.institutions add column if not exists bill_period text not null default 'semester';
alter table nazaha.institutions drop constraint if exists institutions_bill_period_check;
alter table nazaha.institutions add constraint institutions_bill_period_check check (bill_period in ('month','semester'));
alter table nazaha.institutions drop constraint if exists institutions_bill_price_check;
alter table nazaha.institutions add constraint institutions_bill_price_check check (
  nazaha.currency_decimals(bill_currency) is not null and bill_rate >= 0 and bill_flat >= 0
  and bill_flat = round(bill_flat, nazaha.currency_decimals(bill_currency)));

alter table nazaha.invoices alter column amount type numeric(14,3);
alter table nazaha.invoices add column if not exists number          text;
alter table nazaha.invoices add column if not exists period_label    text;
alter table nazaha.invoices add column if not exists received_amount numeric(14,3);
alter table nazaha.invoices add column if not exists received_on     date;
alter table nazaha.invoices add column if not exists paid_note       text;
alter table nazaha.invoices add column if not exists reject_note     text;
alter table nazaha.invoices add column if not exists rejected_by     text;
alter table nazaha.invoices add column if not exists rejected_at     timestamptz;
alter table nazaha.invoices add column if not exists void_reason     text;
alter table nazaha.invoices add column if not exists voided_by       text;
alter table nazaha.invoices add column if not exists voided_at       timestamptz;

update nazaha.invoices v set number = q.number
from (select id, 'INV-' || to_char(issued_at at time zone 'Asia/Amman', 'YYYY') || '-'
             || lpad((row_number() over (partition by to_char(issued_at at time zone 'Asia/Amman', 'YYYY') order by issued_at, id))::text, 4, '0') as number
      from nazaha.invoices) q
where q.id = v.id and v.number is null;
alter table nazaha.invoices alter column number set not null;
create unique index if not exists invoices_number_uq on nazaha.invoices(number);
-- One live invoice per period, whatever the callers do.
create unique index if not exists invoices_live_period_uq on nazaha.invoices(institution_id, period_from) where status <> 'void';
alter table nazaha.invoices drop constraint if exists invoices_money_check;
alter table nazaha.invoices add constraint invoices_money_check check (
  nazaha.currency_decimals(currency) is not null and amount > 0
  and amount = round(amount, nazaha.currency_decimals(currency))
  and (received_amount is null or received_amount = round(received_amount, nazaha.currency_decimals(currency))));

-- ================================================================ billing periods

-- Semesters, with the dates agreed with the university. Monthly universities need no rows.
create table if not exists nazaha.billing_periods (
  id             uuid primary key default gen_random_uuid(),
  institution_id uuid not null references nazaha.institutions(id) on delete cascade,
  label          text not null,
  starts_on      date not null,
  ends_on        date not null,
  created_by     text not null,
  created_at     timestamptz not null default now(),
  constraint billing_periods_dates_check check (ends_on >= starts_on and ends_on - starts_on <= 366),
  constraint billing_periods_label_check check (length(label) between 1 and 80)
);
alter table nazaha.billing_periods enable row level security;
create unique index if not exists billing_periods_start_uq on nazaha.billing_periods(institution_id, starts_on);

create or replace function nazaha.amman_today() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'Asia/Amman')::date $$;

-- The university's billing period that contains a day: none for a semester university between semesters.
create or replace function nazaha.billing_period_at(p_institution uuid, p_day date)
returns table(period_from date, period_to date, label text)
language sql stable security definer set search_path = '' as $$
  select date_trunc('month', p_day)::date, (date_trunc('month', p_day) + interval '1 month - 1 day')::date, to_char(p_day, 'YYYY-MM')
  from nazaha.institutions i where i.id = p_institution and i.bill_period = 'month'
  union all
  select b.starts_on, b.ends_on, b.label
  from nazaha.institutions i join nazaha.billing_periods b on b.institution_id = i.id
  where i.id = p_institution and i.bill_period = 'semester' and p_day between b.starts_on and b.ends_on
$$;

-- ================================================================ who is billed

-- Sessions left out of billing: run under security test mode, or excluded by the owner (a trial, a demo to the university).
create table if not exists nazaha.unbilled_sessions (
  session_id uuid primary key references nazaha.sessions(id) on delete cascade,
  reason     text not null,
  note       text,
  set_by     text,
  set_at     timestamptz not null default now(),
  constraint unbilled_sessions_reason_check check (reason in ('security_test','owner'))
);
alter table nazaha.unbilled_sessions enable row level security;

create or replace function nazaha.tg_unbilled_test_session() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce((select (i.settings->>'security_test')::boolean from nazaha.institutions i where i.id = new.institution_id), false) then
    insert into nazaha.unbilled_sessions(session_id, reason) values (new.id, 'security_test')
    on conflict (session_id) do update set reason = 'security_test';
  end if;
  return null;
end $$;
drop trigger if exists unbilled_test_session on nazaha.sessions;
create trigger unbilled_test_session after insert or update of status on nazaha.sessions
  for each row when (new.status <> 'ended') execute function nazaha.tg_unbilled_test_session();

-- Switching the mode on in the middle of an exam leaves that exam unbilled too.
create or replace function nazaha.tg_unbilled_test_mode() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into nazaha.unbilled_sessions(session_id, reason)
  select s.id, 'security_test' from nazaha.sessions s where s.institution_id = new.id and s.status <> 'ended'
  on conflict (session_id) do update set reason = 'security_test';
  return null;
end $$;
drop trigger if exists unbilled_test_mode on nazaha.institutions;
create trigger unbilled_test_mode after update of settings on nazaha.institutions
  for each row when (coalesce((new.settings->>'security_test')::boolean, false)
                     and not coalesce((old.settings->>'security_test')::boolean, false))
  execute function nazaha.tg_unbilled_test_mode();

-- Every exam held so far at a university that is still in test mode was a test.
insert into nazaha.unbilled_sessions(session_id, reason)
select s.id, 'security_test' from nazaha.sessions s join nazaha.institutions i on i.id = s.institution_id
where coalesce((i.settings->>'security_test')::boolean, false)
on conflict (session_id) do nothing;

create index if not exists sessions_inst_started_idx on nazaha.sessions(institution_id, started_at) where started_at is not null;

-- The billing basis: distinct students with a phone checked in to an exam that started in the period (Amman days).
create or replace function nazaha.active_students(p_institution uuid, p_from date, p_to date)
returns integer language sql stable security definer set search_path = '' as $$
  select count(distinct ss.account_id)::int
  from nazaha.sessions s
  join nazaha.institutions i on i.id = s.institution_id
  join nazaha.session_students ss on ss.session_id = s.id
  join nazaha.accounts a on a.id = ss.account_id
  where s.institution_id = p_institution and i.code <> 'demo' and not a.is_demo
    and ss.state <> 'no_device'
    and s.started_at >= p_from::timestamp at time zone 'Asia/Amman'
    and s.started_at < (p_to + 1)::timestamp at time zone 'Asia/Amman'
    and not exists (select 1 from nazaha.unbilled_sessions u where u.session_id = s.id);
$$;

-- Ended periods with billable students and no live invoice: what can be invoiced now.
create or replace function nazaha.open_billing_periods(p_institution uuid)
returns table(period_from date, period_to date, label text, students integer)
language sql stable security definer set search_path = '' as $$
  select q.period_from, q.period_to, q.label, q.students
  from (
    select p.period_from, p.period_to, p.label, nazaha.active_students(p_institution, p.period_from, p.period_to) as students
    from (
      select m::date as period_from, (m + interval '1 month - 1 day')::date as period_to, to_char(m, 'YYYY-MM') as label
      from nazaha.institutions i,
           generate_series(date_trunc('month', nazaha.amman_today() - interval '24 months'),
                           date_trunc('month', nazaha.amman_today() - interval '1 month'), interval '1 month') m
      where i.id = p_institution and i.bill_period = 'month'
      union all
      select b.starts_on, b.ends_on, b.label
      from nazaha.institutions i join nazaha.billing_periods b on b.institution_id = i.id
      where i.id = p_institution and i.bill_period = 'semester' and b.ends_on < nazaha.amman_today()
    ) p
    where not exists (select 1 from nazaha.invoices v where v.institution_id = p_institution and v.status <> 'void'
                      and v.period_from <= p.period_to and v.period_to >= p.period_from)
  ) q
  where q.students > 0
  order by q.period_from
$$;

-- ================================================================ the invoice computation, shared by preview and issue

create or replace function nazaha.invoice_quote(p_institution uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare i nazaha.institutions; v_label text; v_count int; v_price numeric; v_amount numeric; v_dec int;
begin
  select * into i from nazaha.institutions where id = p_institution;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if i.code = 'demo' then raise exception 'NZ_DEMO_NOT_BILLED' using errcode = '42501'; end if;
  if p_from is null or p_to is null then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select p.label into v_label from nazaha.billing_period_at(p_institution, p_from) p
  where p.period_from = p_from and p.period_to = p_to;
  if not found then raise exception 'NZ_BAD_PERIOD' using errcode = '22023'; end if;
  if p_to >= nazaha.amman_today() then raise exception 'NZ_PERIOD_OPEN' using errcode = '22023'; end if;
  if exists (select 1 from nazaha.invoices v where v.institution_id = p_institution and v.status <> 'void'
             and v.period_from <= p_to and v.period_to >= p_from) then
    raise exception 'NZ_INVOICE_EXISTS' using errcode = '23505';
  end if;
  v_price := case when i.bill_model = 'flat' then i.bill_flat else i.bill_rate end;
  if v_price = 0 then raise exception 'NZ_NO_PRICE' using errcode = '22023'; end if;
  v_count := nazaha.active_students(p_institution, p_from, p_to);
  if v_count = 0 then raise exception 'NZ_NOTHING_TO_BILL' using errcode = '22023'; end if;
  v_dec := nazaha.currency_decimals(i.bill_currency);
  -- A flat price covers one whole period; a per-student total is rounded half up to the currency's smallest unit.
  v_amount := case when i.bill_model = 'flat' then v_price else round(v_count * v_price, v_dec) end;
  return jsonb_build_object(
    'institution', i.name, 'period_from', p_from, 'period_to', p_to, 'period_label', v_label, 'period_kind', i.bill_period,
    'model', i.bill_model, 'basis_count', v_count, 'unit_price', nazaha.price_text(v_price, i.bill_currency),
    'amount', nazaha.money_text(v_amount, v_dec), 'currency', i.bill_currency,
    'raw', jsonb_build_object('price', v_price, 'amount', v_amount));
end $$;

-- One invoice as the panel shows and prints it. Amounts are text so that no client does arithmetic on them.
create or replace function nazaha.invoice_json(v nazaha.invoices, p_institution text)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', v.id, 'number', v.number, 'institution', p_institution, 'institution_id', v.institution_id,
    'period_from', v.period_from, 'period_to', v.period_to, 'period_label', v.period_label,
    'model', v.model, 'basis_count', v.basis_count, 'unit_price', nazaha.price_text(v.rate, v.currency),
    'amount', nazaha.money_text(v.amount, nazaha.currency_decimals(v.currency)), 'currency', v.currency,
    'status', v.status, 'issued_at', v.issued_at,
    'submit_ref', v.submit_ref, 'submit_note', v.submit_note, 'submitted_at', v.submitted_at,
    'reject_note', v.reject_note, 'rejected_at', v.rejected_at,
    'received_amount', nazaha.money_text(v.received_amount, nazaha.currency_decimals(v.currency)),
    'received_on', v.received_on, 'paid_ref', v.paid_ref, 'paid_note', v.paid_note, 'paid_at', v.paid_at,
    'void_reason', v.void_reason, 'voided_at', v.voided_at)
$$;

-- Due and received money of a set of invoices, one line per currency: currencies are never added together.
create or replace function nazaha.invoice_totals(p_institution uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'currency', q.currency,
      'due', nazaha.money_text(q.due, nazaha.currency_decimals(q.currency)),
      'received', nazaha.money_text(q.received, nazaha.currency_decimals(q.currency)),
      'has_due', q.due > 0) order by q.currency), '[]'::jsonb)
  from (select v.currency,
               coalesce(sum(v.amount) filter (where v.status in ('due','submitted')), 0) as due,
               coalesce(sum(v.received_amount) filter (where v.status = 'paid'), 0) as received
        from nazaha.invoices v join nazaha.institutions i on i.id = v.institution_id
        where v.status <> 'void' and i.code <> 'demo' and (p_institution is null or v.institution_id = p_institution)
        group by v.currency) q
$$;

-- ================================================================ owner: pricing and periods

drop function if exists public.nz_owner_set_billing(text,uuid,text,numeric,numeric,text,text);
create or replace function public.nz_owner_set_billing(
  p_token text, p_institution uuid, p_model text, p_price text, p_currency text, p_period text, p_bank text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; i nazaha.institutions; n nazaha.institutions; v_price numeric;
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into i from nazaha.institutions where id = p_institution for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if i.code = 'demo' then raise exception 'NZ_DEMO_NOT_BILLED' using errcode = '42501'; end if;
  if p_model is null or p_model not in ('per_active','flat') or p_period is null or p_period not in ('month','semester') then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  if nazaha.currency_decimals(p_currency) is null then raise exception 'NZ_BAD_CURRENCY' using errcode = '22023'; end if;
  v_price := nazaha.parse_money(p_price, case when p_model = 'flat' then nazaha.currency_decimals(p_currency) else 3 end);
  update nazaha.institutions set
    bill_model = p_model, bill_period = p_period, bill_currency = p_currency,
    bill_rate = case when p_model = 'flat' then 0 else v_price end,
    bill_flat = case when p_model = 'flat' then v_price else 0 end,
    bill_bank = nullif(left(trim(p_bank), 600), '')
  where id = p_institution returning * into n;
  perform nazaha.billing_event('billing_set', v_owner, jsonb_build_object('institution', p_institution,
    'old', jsonb_build_object('model', i.bill_model, 'rate', i.bill_rate, 'flat', i.bill_flat, 'currency', i.bill_currency, 'period', i.bill_period),
    'new', jsonb_build_object('model', n.bill_model, 'rate', n.bill_rate, 'flat', n.bill_flat, 'currency', n.bill_currency, 'period', n.bill_period),
    'bank_changed', i.bill_bank is distinct from n.bill_bank));
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.nz_owner_add_period(p_token text, p_institution uuid, p_label text, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; i nazaha.institutions; v_label text := left(trim(coalesce(p_label, '')), 80); v_id uuid;
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into i from nazaha.institutions where id = p_institution for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if i.code = 'demo' then raise exception 'NZ_DEMO_NOT_BILLED' using errcode = '42501'; end if;
  if v_label = '' or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
    raise exception 'NZ_BAD_PERIOD' using errcode = '22023';
  end if;
  if exists (select 1 from nazaha.billing_periods b where b.institution_id = p_institution
             and b.starts_on <= p_to and b.ends_on >= p_from) then
    raise exception 'NZ_PERIOD_OVERLAP' using errcode = '23505';
  end if;
  insert into nazaha.billing_periods(institution_id, label, starts_on, ends_on, created_by)
  values (p_institution, v_label, p_from, p_to, v_owner) returning id into v_id;
  perform nazaha.billing_event('billing_period_added', v_owner, jsonb_build_object('institution', p_institution,
    'old', null, 'new', jsonb_build_object('period', v_id, 'label', v_label, 'from', p_from, 'to', p_to)));
  return jsonb_build_object('id', v_id);
end $$;

-- A semester that has an invoice keeps its dates; void the invoice first.
create or replace function public.nz_owner_delete_period(p_token text, p_period uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; b nazaha.billing_periods;
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into b from nazaha.billing_periods where id = p_period for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if exists (select 1 from nazaha.invoices v where v.institution_id = b.institution_id and v.status <> 'void'
             and v.period_from = b.starts_on and v.period_to = b.ends_on) then
    raise exception 'NZ_INVOICE_EXISTS' using errcode = '23505';
  end if;
  delete from nazaha.billing_periods where id = b.id;
  perform nazaha.billing_event('billing_period_deleted', v_owner, jsonb_build_object('institution', b.institution_id,
    'old', jsonb_build_object('period', b.id, 'label', b.label, 'from', b.starts_on, 'to', b.ends_on), 'new', null));
  return jsonb_build_object('ok', true);
end $$;

-- ================================================================ owner: which exams are billed

create or replace function public.nz_owner_period_sessions(p_token text, p_institution uuid, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform nazaha.owner_auth(p_token);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
    raise exception 'NZ_BAD_PERIOD' using errcode = '22023';
  end if;
  return coalesce((select jsonb_agg(q.j order by q.started_at desc) from (
    select s.started_at, jsonb_build_object(
      'id', s.id, 'course_name', s.course_name, 'hall_name', s.hall_name, 'started_at', s.started_at,
      'students', (select count(*) from nazaha.session_students ss join nazaha.accounts a on a.id = ss.account_id
                   where ss.session_id = s.id and ss.state <> 'no_device' and not a.is_demo),
      'no_device', (select count(*) from nazaha.session_students ss where ss.session_id = s.id and ss.state = 'no_device'),
      'unbilled', u.reason, 'note', u.note,
      'invoiced', exists (select 1 from nazaha.invoices v where v.institution_id = s.institution_id and v.status <> 'void'
                          and (s.started_at at time zone 'Asia/Amman')::date between v.period_from and v.period_to)) as j
    from nazaha.sessions s
    join nazaha.institutions i on i.id = s.institution_id
    left join nazaha.unbilled_sessions u on u.session_id = s.id
    where s.institution_id = p_institution and i.code <> 'demo'
      and s.started_at >= p_from::timestamp at time zone 'Asia/Amman'
      and s.started_at < (p_to + 1)::timestamp at time zone 'Asia/Amman'
    order by s.started_at desc limit 1000) q), '[]'::jsonb);
end $$;

-- An exam already covered by an invoice keeps its state: void the invoice first.
create or replace function public.nz_owner_set_session_billed(p_token text, p_session uuid, p_billed boolean, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; s nazaha.sessions; u nazaha.unbilled_sessions; v_note text;
begin
  v_owner := nazaha.owner_auth(p_token);
  if p_billed is null then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select * into s from nazaha.sessions where id = p_session for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if exists (select 1 from nazaha.invoices v where v.institution_id = s.institution_id and v.status <> 'void'
             and (s.started_at at time zone 'Asia/Amman')::date between v.period_from and v.period_to) then
    raise exception 'NZ_INVOICE_EXISTS' using errcode = '23505';
  end if;
  select * into u from nazaha.unbilled_sessions where session_id = s.id;
  if u.reason = 'security_test' then raise exception 'NZ_TEST_MODE_SESSION' using errcode = '42501'; end if;
  if p_billed then
    delete from nazaha.unbilled_sessions where session_id = s.id;
  else
    v_note := nazaha.required_reason(p_note);
    insert into nazaha.unbilled_sessions(session_id, reason, note, set_by) values (s.id, 'owner', v_note, v_owner)
    on conflict (session_id) do update set note = excluded.note, set_by = excluded.set_by, set_at = now();
  end if;
  perform nazaha.billing_event('session_billing_set', v_owner, jsonb_build_object('session', s.id, 'institution', s.institution_id,
    'old', jsonb_build_object('billed', u.session_id is null, 'note', u.note),
    'new', jsonb_build_object('billed', p_billed, 'note', v_note)));
  return jsonb_build_object('billed', p_billed);
end $$;

-- ================================================================ owner: invoices

create or replace function public.nz_owner_preview_invoice(p_token text, p_institution uuid, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform nazaha.owner_auth(p_token);
  return nazaha.invoice_quote(p_institution, p_from, p_to) - 'raw' || (
    select jsonb_build_object(
      'sessions_billed', count(*) filter (where u.session_id is null),
      'sessions_test_mode', count(*) filter (where u.reason = 'security_test'),
      'sessions_excluded', count(*) filter (where u.reason = 'owner'))
    from nazaha.sessions s left join nazaha.unbilled_sessions u on u.session_id = s.id
    where s.institution_id = p_institution
      and s.started_at >= p_from::timestamp at time zone 'Asia/Amman'
      and s.started_at < (p_to + 1)::timestamp at time zone 'Asia/Amman');
end $$;

-- The amount is computed from usage, never passed in. The university row is the lock: two owners (or a
-- double click) issuing the same period get one invoice and one NZ_INVOICE_EXISTS.
create or replace function public.nz_owner_issue_invoice(p_token text, p_institution uuid, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; q jsonb; v_id uuid; v_year text; v_number text;
begin
  v_owner := nazaha.owner_auth(p_token);
  perform 1 from nazaha.institutions where id = p_institution for update;
  q := nazaha.invoice_quote(p_institution, p_from, p_to);
  -- Numbers run without gaps inside a year, so they are taken under one lock for all universities.
  perform pg_advisory_xact_lock(hashtext('nazaha.invoice_number'));
  v_year := to_char(nazaha.amman_today(), 'YYYY');
  select 'INV-' || v_year || '-' || lpad((coalesce(max(substr(v.number, 10)::int), 0) + 1)::text, 4, '0') into v_number
  from nazaha.invoices v where v.number like 'INV-' || v_year || '-%';
  insert into nazaha.invoices(institution_id, number, period_from, period_to, period_label, model, rate, basis_count, amount, currency, issued_by)
  values (p_institution, v_number, p_from, p_to, q->>'period_label', q->>'model', (q->'raw'->>'price')::numeric,
          (q->>'basis_count')::int, (q->'raw'->>'amount')::numeric, q->>'currency', v_owner)
  returning id into v_id;
  perform nazaha.billing_event('invoice_issued', v_owner, jsonb_build_object('invoice', v_id, 'number', v_number,
    'institution', p_institution, 'old', null, 'new', q - 'raw' - 'institution' || jsonb_build_object('status', 'due')));
  return q - 'raw' || jsonb_build_object('id', v_id, 'number', v_number);
end $$;

drop function if exists public.nz_owner_confirm_payment(text,uuid,text,text);
create or replace function public.nz_owner_confirm_payment(
  p_token text, p_invoice uuid, p_amount text, p_received_on date, p_ref text, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; v nazaha.invoices; v_amount numeric; v_note text := nullif(left(trim(coalesce(p_note, '')), 300), '');
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into v from nazaha.invoices where id = p_invoice for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v.status not in ('due','submitted') then raise exception 'NZ_INVOICE_STATE' using errcode = '55000'; end if;
  v_amount := nazaha.parse_money(p_amount, nazaha.currency_decimals(v.currency));
  if v_amount = 0 then raise exception 'NZ_BAD_PRICE' using errcode = '22023'; end if;
  if p_received_on is null or p_received_on > nazaha.amman_today() then raise exception 'NZ_BAD_DATE' using errcode = '22023'; end if;
  -- A transfer that differs from the invoice (bank fees, a partial transfer) needs a written explanation.
  if v_amount <> v.amount then v_note := nazaha.required_reason(p_note); end if;
  update nazaha.invoices set status = 'paid', paid_method = 'bank_transfer', paid_ref = nullif(left(trim(p_ref), 80), ''),
    received_amount = v_amount, received_on = p_received_on, paid_note = v_note, confirmed_by = v_owner, paid_at = now()
  where id = v.id;
  perform nazaha.billing_event('invoice_paid', v_owner, jsonb_build_object('invoice', v.id, 'number', v.number,
    'institution', v.institution_id, 'old', jsonb_build_object('status', v.status),
    'new', jsonb_build_object('status', 'paid', 'received_amount', v_amount, 'received_on', p_received_on,
                              'ref', nullif(left(trim(p_ref), 80), ''), 'note', v_note)));
  return jsonb_build_object('ok', true);
end $$;

-- A confirmation made by mistake: the invoice returns to where it was before it.
create or replace function public.nz_owner_unconfirm_payment(p_token text, p_invoice uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; v nazaha.invoices; v_reason text; v_status text;
begin
  v_owner := nazaha.owner_auth(p_token);
  v_reason := nazaha.required_reason(p_reason);
  select * into v from nazaha.invoices where id = p_invoice for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v.status <> 'paid' then raise exception 'NZ_INVOICE_STATE' using errcode = '55000'; end if;
  v_status := case when v.submitted_at is null then 'due' else 'submitted' end;
  update nazaha.invoices set status = v_status, paid_method = null, paid_ref = null, received_amount = null,
    received_on = null, paid_note = null, confirmed_by = null, paid_at = null
  where id = v.id;
  perform nazaha.billing_event('invoice_unpaid', v_owner, jsonb_build_object('invoice', v.id, 'number', v.number,
    'institution', v.institution_id, 'reason', v_reason,
    'old', jsonb_build_object('status', 'paid', 'received_amount', v.received_amount, 'received_on', v.received_on,
                              'ref', v.paid_ref, 'note', v.paid_note, 'confirmed_by', v.confirmed_by),
    'new', jsonb_build_object('status', v_status)));
  return jsonb_build_object('status', v_status);
end $$;

-- The transfer the university reported did not arrive: back to due, and the university reads why.
create or replace function public.nz_owner_reject_payment(p_token text, p_invoice uuid, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; v nazaha.invoices; v_note text;
begin
  v_owner := nazaha.owner_auth(p_token);
  v_note := nazaha.required_reason(p_note);
  select * into v from nazaha.invoices where id = p_invoice for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v.status <> 'submitted' then raise exception 'NZ_INVOICE_STATE' using errcode = '55000'; end if;
  update nazaha.invoices set status = 'due', submit_ref = null, submit_note = null, submitted_at = null,
    reject_note = v_note, rejected_by = v_owner, rejected_at = now()
  where id = v.id;
  perform nazaha.billing_event('invoice_claim_rejected', v_owner, jsonb_build_object('invoice', v.id, 'number', v.number,
    'institution', v.institution_id, 'reason', v_note,
    'old', jsonb_build_object('status', 'submitted', 'ref', v.submit_ref, 'note', v.submit_note, 'submitted_at', v.submitted_at),
    'new', jsonb_build_object('status', 'due')));
  return jsonb_build_object('ok', true);
end $$;

-- A paid invoice is never voided directly: undo the confirmation first, so both steps are on record.
drop function if exists public.nz_owner_void_invoice(text,uuid);
create or replace function public.nz_owner_void_invoice(p_token text, p_invoice uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; v nazaha.invoices; v_reason text;
begin
  v_owner := nazaha.owner_auth(p_token);
  v_reason := nazaha.required_reason(p_reason);
  select * into v from nazaha.invoices where id = p_invoice for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v.status = 'paid' then raise exception 'NZ_CANNOT_VOID' using errcode = '42501'; end if;
  if v.status = 'void' then raise exception 'NZ_INVOICE_STATE' using errcode = '55000'; end if;
  update nazaha.invoices set status = 'void', void_reason = v_reason, voided_by = v_owner, voided_at = now() where id = v.id;
  perform nazaha.billing_event('invoice_void', v_owner, jsonb_build_object('invoice', v.id, 'number', v.number,
    'institution', v.institution_id, 'reason', v_reason,
    'old', jsonb_build_object('status', v.status, 'ref', v.submit_ref), 'new', jsonb_build_object('status', 'void')));
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.nz_owner_billing(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform nazaha.owner_auth(p_token);
  return jsonb_build_object(
    'today', nazaha.amman_today(),
    'currencies', (select jsonb_agg(jsonb_build_object('code', c, 'decimals', nazaha.currency_decimals(c)))
                   from unnest(array['JOD','SAR','AED','EGP','USD']) c),
    'totals', nazaha.invoice_totals(null),
    'institutions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'name', i.name, 'code', i.code, 'model', i.bill_model, 'period', i.bill_period,
        'price', trim_scale(case when i.bill_model = 'flat' then i.bill_flat else i.bill_rate end)::text,
        'price_text', nazaha.price_text(case when i.bill_model = 'flat' then i.bill_flat else i.bill_rate end, i.bill_currency),
        'currency', i.bill_currency, 'bank', i.bill_bank,
        'security_test', coalesce((i.settings->>'security_test')::boolean, false),
        'totals', nazaha.invoice_totals(i.id),
        'current', (select jsonb_build_object('from', p.period_from, 'to', p.period_to, 'label', p.label,
                      'students', nazaha.active_students(i.id, p.period_from, p.period_to))
                    from nazaha.billing_period_at(i.id, nazaha.amman_today()) p),
        'open', coalesce((select jsonb_agg(jsonb_build_object('from', o.period_from, 'to', o.period_to, 'label', o.label,
                      'students', o.students) order by o.period_from) from nazaha.open_billing_periods(i.id) o), '[]'::jsonb),
        'periods', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'label', b.label, 'from', b.starts_on, 'to', b.ends_on,
                      'invoiced', exists (select 1 from nazaha.invoices v where v.institution_id = i.id and v.status <> 'void'
                                          and v.period_from = b.starts_on and v.period_to = b.ends_on)) order by b.starts_on desc)
                    from nazaha.billing_periods b where b.institution_id = i.id), '[]'::jsonb)
      ) order by i.name) from nazaha.institutions i where i.code <> 'demo'), '[]'::jsonb),
    'invoices', coalesce((select jsonb_agg(nazaha.invoice_json(v, i.name) order by v.issued_at desc, v.number desc)
      from nazaha.invoices v join nazaha.institutions i on i.id = v.institution_id where i.code <> 'demo'), '[]'::jsonb));
end $$;

-- ================================================================ university admin

-- Money is the admin's business: a faculty officer (dean) no longer reads it.
create or replace function public.nz_admin_invoices(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; i nazaha.institutions;
begin
  c := nazaha.auth(p_token, array['admin']);
  select * into i from nazaha.institutions where id = c.institution_id;
  return jsonb_build_object(
    'institution', i.name, 'bank', i.bill_bank, 'can_pay', true,
    'model', i.bill_model, 'period', i.bill_period, 'currency', i.bill_currency,
    'price_text', nazaha.price_text(case when i.bill_model = 'flat' then i.bill_flat else i.bill_rate end, i.bill_currency),
    'current', (select jsonb_build_object('from', p.period_from, 'to', p.period_to, 'label', p.label,
                  'students', nazaha.active_students(i.id, p.period_from, p.period_to))
                from nazaha.billing_period_at(i.id, nazaha.amman_today()) p),
    'totals', nazaha.invoice_totals(c.institution_id),
    'invoices', coalesce((select jsonb_agg(nazaha.invoice_json(v, i.name) - 'paid_note' order by v.issued_at desc, v.number desc)
      from nazaha.invoices v where v.institution_id = c.institution_id), '[]'::jsonb));
end $$;

-- The university reports a transfer; the owner then confirms or rejects it.
create or replace function public.nz_admin_submit_payment(p_token text, p_invoice uuid, p_ref text, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v nazaha.invoices; v_ref text := nullif(left(trim(coalesce(p_ref, '')), 80), '');
begin
  c := nazaha.auth(p_token, array['admin']); perform nazaha.deny_demo_write(c);
  if v_ref is null then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select * into v from nazaha.invoices where id = p_invoice and institution_id = c.institution_id for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v.status <> 'due' then raise exception 'NZ_INVOICE_STATE' using errcode = '55000'; end if;
  update nazaha.invoices set status = 'submitted', submit_ref = v_ref,
    submit_note = nullif(left(trim(p_note), 300), ''), submitted_at = now(), reject_note = null, rejected_by = null, rejected_at = null
  where id = v.id;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (c.account_id, c.account_id, 'invoice_submitted', jsonb_build_object('invoice', v.id, 'number', v.number,
    'institution', v.institution_id, 'old', jsonb_build_object('status', 'due', 'reject_note', v.reject_note),
    'new', jsonb_build_object('status', 'submitted', 'ref', v_ref)), 'admin');
  return jsonb_build_object('ok', true);
end $$;

-- ================================================================ owner overview: the number shown is the invoice basis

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

-- active_students is now the billable count of the university's current billing period, not of the range asked for.
select pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
  $a$        'active_students', (select count(distinct ss.account_id) from nazaha.session_students ss
                       join nazaha.sessions s on s.id = ss.session_id join nazaha.accounts a on a.id = ss.account_id
                       where s.institution_id = i.id and not a.is_demo
                         and (s.created_at at time zone 'Asia/Amman')::date between v_from and v_to),
$a$,
  $b$        'active_students', coalesce((select nazaha.active_students(i.id, p.period_from, p.period_to)
                       from nazaha.billing_period_at(i.id, nazaha.amman_today()) p), 0),
        'bill_period', (select jsonb_build_object('from', p.period_from, 'to', p.period_to, 'label', p.label)
                       from nazaha.billing_period_at(i.id, nazaha.amman_today()) p),
$b$);

-- ================================================================ grants

revoke all on function nazaha.currency_decimals(text) from public, anon, authenticated;
revoke all on function nazaha.money_text(numeric,integer) from public, anon, authenticated;
revoke all on function nazaha.price_text(numeric,text) from public, anon, authenticated;
revoke all on function nazaha.parse_money(text,integer) from public, anon, authenticated;
revoke all on function nazaha.required_reason(text) from public, anon, authenticated;
revoke all on function nazaha.billing_event(text,text,jsonb) from public, anon, authenticated;
revoke all on function nazaha.amman_today() from public, anon, authenticated;
revoke all on function nazaha.billing_period_at(uuid,date) from public, anon, authenticated;
revoke all on function nazaha.tg_unbilled_test_session() from public, anon, authenticated;
revoke all on function nazaha.tg_unbilled_test_mode() from public, anon, authenticated;
revoke all on function nazaha.active_students(uuid,date,date) from public, anon, authenticated;
revoke all on function nazaha.open_billing_periods(uuid) from public, anon, authenticated;
revoke all on function nazaha.invoice_quote(uuid,date,date) from public, anon, authenticated;
revoke all on function nazaha.invoice_json(nazaha.invoices,text) from public, anon, authenticated;
revoke all on function nazaha.invoice_totals(uuid) from public, anon, authenticated;

revoke all on function public.nz_owner_set_billing(text,uuid,text,text,text,text,text) from public;
revoke all on function public.nz_owner_add_period(text,uuid,text,date,date) from public;
revoke all on function public.nz_owner_delete_period(text,uuid) from public;
revoke all on function public.nz_owner_period_sessions(text,uuid,date,date) from public;
revoke all on function public.nz_owner_set_session_billed(text,uuid,boolean,text) from public;
revoke all on function public.nz_owner_preview_invoice(text,uuid,date,date) from public;
revoke all on function public.nz_owner_confirm_payment(text,uuid,text,date,text,text) from public;
revoke all on function public.nz_owner_unconfirm_payment(text,uuid,text) from public;
revoke all on function public.nz_owner_reject_payment(text,uuid,text) from public;
revoke all on function public.nz_owner_void_invoice(text,uuid,text) from public;
grant execute on function public.nz_owner_set_billing(text,uuid,text,text,text,text,text) to anon, authenticated;
grant execute on function public.nz_owner_add_period(text,uuid,text,date,date) to anon, authenticated;
grant execute on function public.nz_owner_delete_period(text,uuid) to anon, authenticated;
grant execute on function public.nz_owner_period_sessions(text,uuid,date,date) to anon, authenticated;
grant execute on function public.nz_owner_set_session_billed(text,uuid,boolean,text) to anon, authenticated;
grant execute on function public.nz_owner_preview_invoice(text,uuid,date,date) to anon, authenticated;
grant execute on function public.nz_owner_confirm_payment(text,uuid,text,date,text,text) to anon, authenticated;
grant execute on function public.nz_owner_unconfirm_payment(text,uuid,text) to anon, authenticated;
grant execute on function public.nz_owner_reject_payment(text,uuid,text) to anon, authenticated;
grant execute on function public.nz_owner_void_invoice(text,uuid,text) to anon, authenticated;
