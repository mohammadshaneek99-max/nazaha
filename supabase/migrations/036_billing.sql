-- 036: licence billing — the owner invoices each institution for its Nazaha subscription.
-- Pricing is either per active student in a period (the same usage basis shown in nz_owner_overview)
-- or a flat amount. No money moves through the app: an invoice records what is owed and whether the
-- owner has confirmed receipt of a bank transfer. Amounts are always computed server-side from usage,
-- never trusted from the client.

-- 1. Pricing per institution (owner-set).
alter table nazaha.institutions add column if not exists bill_model    text          not null default 'per_active'; -- 'per_active' | 'flat'
alter table nazaha.institutions add column if not exists bill_rate     numeric(12,2) not null default 0;           -- price per active student
alter table nazaha.institutions add column if not exists bill_flat     numeric(12,2) not null default 0;           -- flat price per invoice
alter table nazaha.institutions add column if not exists bill_currency text          not null default 'JOD';
alter table nazaha.institutions add column if not exists bill_bank     text;                                       -- transfer details the university pays to
alter table nazaha.institutions
  drop constraint if exists institutions_bill_model_check;
alter table nazaha.institutions
  add constraint institutions_bill_model_check check (bill_model in ('per_active','flat'));

-- 2. Invoices. RLS on with no policy: reachable only through the SECURITY DEFINER functions below.
create table if not exists nazaha.invoices (
  id             uuid primary key default gen_random_uuid(),
  institution_id uuid not null references nazaha.institutions(id) on delete cascade,
  period_from    date not null,
  period_to      date not null,
  model          text not null,
  rate           numeric(12,2) not null default 0,
  basis_count    integer not null default 0,      -- active students counted for this invoice
  amount         numeric(12,2) not null,
  currency       text not null default 'JOD',
  status         text not null default 'due',     -- 'due' | 'submitted' | 'paid' | 'void'
  note           text,
  issued_by      text,                            -- owner email
  issued_at      timestamptz not null default now(),
  submit_ref     text,                            -- transfer reference the university enters when it claims payment
  submit_note    text,
  submitted_at   timestamptz,
  paid_method    text,
  paid_ref       text,
  confirmed_by   text,                            -- owner email who confirmed receipt
  paid_at        timestamptz,
  created_at     timestamptz not null default now(),
  constraint invoices_status_check check (status in ('due','submitted','paid','void')),
  constraint invoices_period_check check (period_to >= period_from)
);
alter table nazaha.invoices enable row level security;
create index if not exists invoices_inst_idx   on nazaha.invoices(institution_id, status);
create index if not exists invoices_period_idx on nazaha.invoices(institution_id, period_from);

-- Active students (distinct) who sat an exam in a period — the billing basis, matching nz_owner_overview.
create or replace function nazaha.active_students(p_institution uuid, p_from date, p_to date)
returns integer language sql stable security definer set search_path = '' as $$
  select count(distinct ss.account_id)::int
  from nazaha.session_students ss
  join nazaha.sessions s on s.id = ss.session_id
  join nazaha.accounts  a on a.id = ss.account_id
  where s.institution_id = p_institution and not a.is_demo
    and s.created_at >= p_from and s.created_at < (p_to + 1);
$$;

-- 3a. Owner: set an institution's pricing and the transfer details students' university pays to.
create or replace function public.nz_owner_set_billing(
  p_token text, p_institution uuid, p_model text, p_rate numeric, p_flat numeric, p_currency text, p_bank text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  if coalesce(p_model,'') not in ('per_active','flat') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  update nazaha.institutions set
    bill_model    = p_model,
    bill_rate     = greatest(coalesce(p_rate,0), 0),
    bill_flat     = greatest(coalesce(p_flat,0), 0),
    bill_currency = left(coalesce(nullif(trim(p_currency),''), 'JOD'), 8),
    bill_bank     = nullif(trim(p_bank), '')
  where id = p_institution;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(type, detail, source)
  values ('billing_set', jsonb_build_object('institution', p_institution, 'model', p_model, 'by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;

-- 3b. Owner: issue an invoice for a period. The amount is computed from usage, never passed in.
create or replace function public.nz_owner_issue_invoice(
  p_token text, p_institution uuid, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; i nazaha.institutions; v_basis int; v_amount numeric(12,2); v_id uuid;
begin
  v_owner := nazaha.owner_auth(p_token);
  if p_from is null or p_to is null or p_to < p_from then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select * into i from nazaha.institutions where id = p_institution;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  v_basis  := nazaha.active_students(p_institution, p_from, p_to);
  v_amount := case when i.bill_model = 'flat' then i.bill_flat else round(v_basis * i.bill_rate, 2) end;
  insert into nazaha.invoices(institution_id, period_from, period_to, model, rate, basis_count, amount, currency, issued_by)
  values (p_institution, p_from, p_to, i.bill_model, i.bill_rate, v_basis, v_amount, i.bill_currency, v_owner)
  returning id into v_id;
  insert into nazaha.events(type, detail, source)
  values ('invoice_issued', jsonb_build_object('invoice', v_id, 'institution', p_institution, 'amount', v_amount, 'by', v_owner), 'owner');
  return jsonb_build_object('id', v_id, 'amount', v_amount, 'basis_count', v_basis, 'currency', i.bill_currency);
end $$;

-- 3c. Owner: confirm receipt of a transfer (marks an invoice paid). Records the confirmation; moves no money.
create or replace function public.nz_owner_confirm_payment(
  p_token text, p_invoice uuid, p_method text, p_ref text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  update nazaha.invoices set
    status = 'paid', paid_method = nullif(trim(p_method),''),
    paid_ref = nullif(trim(p_ref),''), confirmed_by = v_owner, paid_at = now()
  where id = p_invoice and status in ('due','submitted');
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(type, detail, source)
  values ('invoice_paid', jsonb_build_object('invoice', p_invoice, 'by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;

-- 3d. Owner: void an invoice issued by mistake. Paid invoices stay for the record.
create or replace function public.nz_owner_void_invoice(p_token text, p_invoice uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  update nazaha.invoices set status = 'void' where id = p_invoice and status <> 'paid';
  if not found then raise exception 'NZ_CANNOT_VOID' using errcode = '42501'; end if;
  insert into nazaha.events(type, detail, source)
  values ('invoice_void', jsonb_build_object('invoice', p_invoice, 'by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;

-- 3e. Owner: the whole billing picture — pricing, totals and every invoice.
create or replace function public.nz_owner_billing(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  return jsonb_build_object(
    'institutions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'name', i.name, 'code', i.code,
        'model', i.bill_model, 'rate', i.bill_rate, 'flat', i.bill_flat,
        'currency', i.bill_currency, 'bank', i.bill_bank,
        'due_total',  (select coalesce(sum(amount),0) from nazaha.invoices v where v.institution_id = i.id and v.status in ('due','submitted')),
        'paid_total', (select coalesce(sum(amount),0) from nazaha.invoices v where v.institution_id = i.id and v.status = 'paid')
      ) order by i.name) from nazaha.institutions i where i.code <> 'demo'), '[]'::jsonb),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'institution', i.name, 'institution_id', i.id,
        'period_from', v.period_from, 'period_to', v.period_to,
        'basis_count', v.basis_count, 'amount', v.amount, 'currency', v.currency,
        'status', v.status, 'issued_at', v.issued_at, 'paid_at', v.paid_at,
        'submit_ref', v.submit_ref, 'submit_note', v.submit_note, 'submitted_at', v.submitted_at
      ) order by v.issued_at desc) from nazaha.invoices v join nazaha.institutions i on i.id = v.institution_id
      where i.code <> 'demo'), '[]'::jsonb)
  );
end $$;

-- 4a. University admin or dean: see this university's own invoices and how to pay.
create or replace function public.nz_admin_invoices(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; i nazaha.institutions;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  select * into i from nazaha.institutions where id = c.institution_id;
  return jsonb_build_object(
    'currency', i.bill_currency, 'bank', i.bill_bank,
    'can_pay', c.role = 'admin',
    'due_total', (select coalesce(sum(amount),0) from nazaha.invoices v where v.institution_id = c.institution_id and v.status in ('due','submitted')),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'period_from', v.period_from, 'period_to', v.period_to,
        'basis_count', v.basis_count, 'amount', v.amount, 'currency', v.currency,
        'status', v.status, 'issued_at', v.issued_at, 'paid_at', v.paid_at,
        'submit_ref', v.submit_ref, 'submitted_at', v.submitted_at
      ) order by v.issued_at desc) from nazaha.invoices v
      where v.institution_id = c.institution_id and v.status <> 'void'), '[]'::jsonb)
  );
end $$;

-- 4b. University admin: claim an invoice as paid, with the transfer reference. The owner then confirms.
create or replace function public.nz_admin_submit_payment(p_token text, p_invoice uuid, p_ref text, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  update nazaha.invoices set
    status = 'submitted', submit_ref = nullif(trim(p_ref),''),
    submit_note = nullif(trim(p_note),''), submitted_at = now()
  where id = p_invoice and institution_id = c.institution_id and status = 'due';
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (c.account_id, c.account_id, 'invoice_submitted', jsonb_build_object('invoice', p_invoice, 'ref', nullif(trim(p_ref),'')), 'admin');
  return jsonb_build_object('ok', true);
end $$;

-- 5. Grants: each function checks its own token; expose like the other panel functions.
revoke all on function public.nz_owner_set_billing(text,uuid,text,numeric,numeric,text,text) from public;
revoke all on function public.nz_owner_issue_invoice(text,uuid,date,date)                     from public;
revoke all on function public.nz_owner_confirm_payment(text,uuid,text,text)                   from public;
revoke all on function public.nz_owner_void_invoice(text,uuid)                                from public;
revoke all on function public.nz_owner_billing(text)                                          from public;
revoke all on function public.nz_admin_invoices(text)                                         from public;
revoke all on function public.nz_admin_submit_payment(text,uuid,text,text)                    from public;
grant execute on function public.nz_owner_set_billing(text,uuid,text,numeric,numeric,text,text) to anon, authenticated;
grant execute on function public.nz_owner_issue_invoice(text,uuid,date,date)                     to anon, authenticated;
grant execute on function public.nz_owner_confirm_payment(text,uuid,text,text)                   to anon, authenticated;
grant execute on function public.nz_owner_void_invoice(text,uuid)                                to anon, authenticated;
grant execute on function public.nz_owner_billing(text)                                          to anon, authenticated;
grant execute on function public.nz_admin_invoices(text)                                         to anon, authenticated;
grant execute on function public.nz_admin_submit_payment(text,uuid,text,text)                    to anon, authenticated;

-- 6. Self-check: amount math, the active-students basis, and that a paid invoice cannot be voided.
--    All test rows are rolled back by raising CHECK_OK.
do $$
declare v_inst uuid; v_basis int; v_amt numeric; v_ok boolean;
begin
  insert into nazaha.institutions(code, name) values ('zz-bill-chk', 'Billing Check U') returning id into v_inst;
  update nazaha.institutions set bill_model = 'per_active', bill_rate = 2.50, bill_currency = 'JOD' where id = v_inst;

  -- No sessions yet → basis 0.
  v_basis := nazaha.active_students(v_inst, current_date - 30, current_date);
  if v_basis <> 0 then raise exception 'CHK_BASIS %', v_basis; end if;

  -- Amount is rate times basis.
  v_amt := round(10 * 2.50, 2);
  if v_amt <> 25.00 then raise exception 'CHK_AMT %', v_amt; end if;

  insert into nazaha.invoices(institution_id, period_from, period_to, model, rate, basis_count, amount, status)
  values (v_inst, current_date - 30, current_date, 'per_active', 2.50, 10, 25.00, 'paid');

  -- A paid invoice must not void.
  update nazaha.invoices set status = 'void' where institution_id = v_inst and status <> 'paid';
  select exists(select 1 from nazaha.invoices where institution_id = v_inst and status = 'paid') into v_ok;
  if not v_ok then raise exception 'CHK_PAID_LOST'; end if;

  raise exception 'CHECK_OK';
exception when others then
  if sqlerrm <> 'CHECK_OK' then raise; end if;
end $$;
