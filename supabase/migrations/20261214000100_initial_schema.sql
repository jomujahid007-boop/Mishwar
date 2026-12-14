-- Mishwar foundation schema. Apply to a NEW Mishwar Supabase project only.
create extension if not exists pgcrypto;

create type public.app_role as enum ('owner','staff','customer','courier','merchant');
create type public.account_status as enum ('pending','active','suspended','blocked','deleted');
create type public.payment_status as enum ('pending','verified','rejected','refunded');
create type public.order_status as enum ('PLACED','ACCEPTED','PREPARING','READY','ASSIGNED','PICKED_UP','ON_THE_WAY','DELIVERED','REJECTED','CANCELLED','EXPIRED');

create schema if not exists private;
revoke all on schema private from public, anon;

grant usage on schema private to authenticated;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'customer',
  status public.account_status not null default 'pending',
  display_name text not null,
  phone_e164 text unique,
  preferred_language text not null default 'ar' check (preferred_language in ('ar','en')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index profiles_role_status_idx on public.profiles(role,status);

create table public.owner_auth (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  totp_enrolled boolean not null default false,
  recovery_codes_hash text[],
  last_fresh_auth_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.staff_permissions (
  id uuid primary key default gen_random_uuid(),
  staff_user_id uuid not null references public.profiles(id) on delete cascade,
  area text not null check (area in ('cities','merchants','couriers','finance','orders','content','support','staff','security')),
  can_view boolean not null default false,
  can_manage boolean not null default false,
  unique(staff_user_id,area),
  check (not can_manage or can_view)
);
create table public.staff_cities (
  staff_user_id uuid not null references public.profiles(id) on delete cascade,
  city_id uuid not null,
  primary key(staff_user_id,city_id)
);
create table public.staff_desks (
  staff_user_id uuid not null references public.profiles(id) on delete cascade,
  desk text not null check (desk in ('reception','disputes','finance','stores','couriers','marketing')),
  primary key(staff_user_id,desk)
);

create table public.cities (
  id uuid primary key default gen_random_uuid(),
  name_ar text not null,
  name_en text not null,
  slug text not null unique,
  is_active boolean not null default true,
  minimum_order_sdg bigint not null default 0 check (minimum_order_sdg >= 0),
  map_center_lat double precision,
  map_center_lng double precision,
  created_at timestamptz not null default now()
);
alter table public.staff_cities add constraint staff_cities_city_fk foreign key(city_id) references public.cities(id) on delete cascade;

create table public.stores (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid references public.profiles(id) on delete restrict,
  city_id uuid not null references public.cities(id),
  vertical text not null check (vertical in ('restaurant','pharmacy','supermarket')),
  name text not null,
  slug text not null unique,
  description text,
  address_text text,
  latitude double precision,
  longitude double precision,
  logo_path text,
  cover_path text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','suspended')),
  is_open boolean not null default false,
  is_verified boolean not null default false,
  is_demo boolean not null default false,
  minimum_order_sdg bigint not null default 0 check (minimum_order_sdg >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index stores_city_vertical_status_idx on public.stores(city_id,vertical,status,is_open);
create table public.store_payment_profiles (
  store_id uuid primary key references public.stores(id) on delete cascade,
  bank_name text not null,
  account_name text not null,
  account_number text not null,
  transfer_instructions text,
  is_verified boolean not null default false,
  verified_at timestamptz,
  updated_at timestamptz not null default now(),
  check(length(trim(bank_name)) between 2 and 100),
  check(length(trim(account_name)) between 2 and 120),
  check(length(trim(account_number)) between 4 and 80)
);
create table public.store_hours (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  weekday smallint not null check (weekday between 0 and 6),
  opens_at time,
  closes_at time,
  is_closed boolean not null default false,
  unique(store_id,weekday)
);
create table public.categories (
  id uuid primary key default gen_random_uuid(),
  store_id uuid references public.stores(id) on delete cascade,
  vertical text not null check (vertical in ('restaurant','pharmacy','supermarket')),
  name_ar text not null,
  name_en text not null,
  sort_order integer not null default 0,
  is_active boolean not null default true
);
create table public.products (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  category_id uuid references public.categories(id) on delete set null,
  name_ar text not null,
  name_en text,
  description text,
  price_sdg bigint not null check (price_sdg >= 0),
  image_path text,
  is_available boolean not null default true,
  requires_prescription boolean not null default false,
  is_demo boolean not null default false,
  created_at timestamptz not null default now()
);
create index products_store_available_idx on public.products(store_id,is_available);
create table public.option_groups (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  name_ar text not null,
  is_required boolean not null default false,
  min_select integer not null default 0 check (min_select >= 0),
  max_select integer not null default 1 check (max_select >= min_select)
);
create table public.options (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.option_groups(id) on delete cascade,
  name_ar text not null,
  price_delta_sdg bigint not null default 0
);

create table public.addresses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  label text not null,
  address_text text not null,
  latitude double precision not null,
  longitude double precision not null,
  building text,
  floor text,
  notes text,
  created_at timestamptz not null default now()
);
create index addresses_user_idx on public.addresses(user_id);

create table public.courier_profiles (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  city_id uuid references public.cities(id),
  vehicle_type text not null,
  vehicle_plate text not null,
  id_document_path text,
  licence_path text,
  photo_path text,
  payout_method text,
  payout_account_name text,
  payout_account_ref_encrypted text,
  approval_status text not null default 'pending' check (approval_status in ('pending','approved','rejected','suspended')),
  is_online boolean not null default false,
  last_location_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.courier_devices (
  id uuid primary key default gen_random_uuid(),
  courier_user_id uuid not null unique references public.courier_profiles(user_id) on delete cascade,
  device_fingerprint_hash text not null unique,
  approved_at timestamptz,
  approved_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
create table public.courier_device_requests (
  id uuid primary key default gen_random_uuid(),
  courier_user_id uuid not null references public.courier_profiles(user_id) on delete cascade,
  device_fingerprint_hash text not null check(device_fingerprint_hash ~ '^[0-9a-f]{64}
  id bigint generated always as identity primary key,
  courier_user_id uuid not null references public.courier_profiles(user_id) on delete cascade,
  latitude double precision not null,
  longitude double precision not null,
  accuracy_m double precision,
  recorded_at timestamptz not null default now()
);
create index courier_locations_recent_idx on public.courier_locations(courier_user_id,recorded_at desc);

create or replace function public.touch_courier_location_profile()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $mishwar$
begin
  update public.courier_profiles set last_location_at=new.recorded_at where user_id=new.courier_user_id;
  return new;
end;
$mishwar$;
revoke all on function public.touch_courier_location_profile() from public,anon,authenticated;
create trigger courier_location_updates_profile after insert on public.courier_locations
for each row execute function public.touch_courier_location_profile();

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number bigint generated always as identity unique,
  customer_user_id uuid not null references public.profiles(id),
  store_id uuid references public.stores(id),
  courier_user_id uuid references public.courier_profiles(user_id),
  city_id uuid not null references public.cities(id),
  address_id uuid references public.addresses(id),
  delivery_address_snapshot jsonb not null default '{}'::jsonb,
  store_name_snapshot text not null default '',
  order_type text not null default 'store' check (order_type in ('store','errand','family')),
  status public.order_status not null default 'PLACED',
  payment_status public.payment_status not null default 'pending',
  payment_details_snapshot jsonb not null default '{}'::jsonb,
  currency text not null default 'SDG' check(currency='SDG'),
  items_subtotal_sdg bigint not null default 0 check(items_subtotal_sdg >= 0),
  delivery_fee_sdg bigint not null default 0 check(delivery_fee_sdg >= 0),
  tip_sdg bigint not null default 0 check(tip_sdg >= 0),
  abroad_fee_sdg bigint not null default 0 check(abroad_fee_sdg >= 0),
  total_sdg bigint not null default 0 check(total_sdg >= 0),
  courier_percent integer not null default 40 check(courier_percent between 0 and 100),
  courier_share_sdg bigint not null default 0 check(courier_share_sdg >= 0),
  platform_share_sdg bigint not null default 0 check(platform_share_sdg >= 0),
  expected_delivery_at timestamptz,
  needs_review boolean not null default false,
  handover_code_hash text,
  handover_verified_at timestamptz,
  handover_attempts integer not null default 0 check(handover_attempts between 0 and 20),
  tracking_token_hash text unique,
  recipient_name text,
  recipient_phone text,
  gift_note text,
  pickup_latitude double precision,
  pickup_longitude double precision,
  dropoff_latitude double precision,
  dropoff_longitude double precision,
  distance_km numeric(6,1),
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(customer_user_id,idempotency_key),
  check(courier_share_sdg + platform_share_sdg = delivery_fee_sdg)
);
create index orders_customer_created_idx on public.orders(customer_user_id,created_at desc);
create index orders_store_status_idx on public.orders(store_id,status,created_at);
create index orders_courier_status_idx on public.orders(courier_user_id,status,created_at);
create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id),
  product_name_snapshot text not null,
  quantity integer not null check(quantity between 1 and 100),
  unit_price_sdg bigint not null check(unit_price_sdg >= 0),
  options_snapshot jsonb not null default '[]'::jsonb,
  line_total_sdg bigint not null check(line_total_sdg >= 0)
);
create table public.order_events (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id) on delete cascade,
  from_status public.order_status,
  to_status public.order_status not null,
  actor_user_id uuid references public.profiles(id),
  reason text,
  created_at timestamptz not null default now()
);
create index order_events_order_idx on public.order_events(order_id,id);

create table public.offers (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  courier_user_id uuid not null references public.courier_profiles(user_id),
  status text not null default 'offered' check(status in ('offered','accepted','declined','expired','cancelled')),
  expires_at timestamptz not null,
  responded_at timestamptz,
  created_at timestamptz not null default now()
);
create index offers_courier_pending_idx on public.offers(courier_user_id,status,expires_at);
create unique index offers_order_courier_unique on public.offers(order_id,courier_user_id);
create table public.ratings (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  author_user_id uuid not null references public.profiles(id),
  target_user_id uuid references public.profiles(id),
  store_id uuid references public.stores(id),
  score smallint not null check(score between 1 and 5),
  comment text,
  created_at timestamptz not null default now()
);
create table public.receipts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id),
  private_path text not null,
  sha256_hash text not null,
  perceptual_hash text,
  transaction_reference text not null unique,
  amount_sdg bigint not null check(amount_sdg > 0),
  verification_status text not null default 'pending' check(verification_status in ('pending','verified','rejected')),
  created_at timestamptz not null default now(),
  unique(sha256_hash)
);
create table public.fraud_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id),
  event_type text not null,
  severity text not null default 'warning' check(severity in ('info','warning','critical')),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.ledger_accounts (
  code text primary key,
  name_ar text not null,
  normal_balance text not null check(normal_balance in ('debit','credit'))
);
create table public.ledger_journals (
  id uuid primary key default gen_random_uuid(),
  event_type text not null,
  reference_id text not null,
  description text not null,
  posted_at timestamptz not null default now(),
  created_by uuid references public.profiles(id),
  unique(event_type,reference_id)
);
create table public.ledger_lines (
  id bigint generated always as identity primary key,
  journal_id uuid not null references public.ledger_journals(id) on delete restrict,
  account_code text not null references public.ledger_accounts(code),
  debit_sdg bigint not null default 0 check(debit_sdg >= 0),
  credit_sdg bigint not null default 0 check(credit_sdg >= 0),
  check ((debit_sdg = 0) <> (credit_sdg = 0))
);
create index ledger_lines_journal_idx on public.ledger_lines(journal_id);
create table public.statements (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  period_start date not null,
  period_end date not null,
  amount_due_sdg bigint not null check(amount_due_sdg >= 0),
  status text not null default 'unpaid' check(status in ('unpaid','pending_review','paid','rejected','overdue')),
  due_at timestamptz,
  created_at timestamptz not null default now(),
  unique(store_id,period_start,period_end)
);
create table public.statement_payments (
  id uuid primary key default gen_random_uuid(),
  statement_id uuid not null references public.statements(id),
  receipt_path text not null,
  reference text not null,
  amount_sdg bigint not null check(amount_sdg > 0),
  status text not null default 'pending' check(status in ('pending','received','rejected')),
  created_at timestamptz not null default now()
);
create table public.payouts (
  id uuid primary key default gen_random_uuid(),
  courier_user_id uuid not null references public.courier_profiles(user_id),
  amount_sdg bigint not null check(amount_sdg >= 0),
  period_start timestamptz not null,
  period_end timestamptz not null,
  status text not null default 'pending' check(status in ('pending','sent','disputed','cancelled')),
  transfer_reference text,
  sent_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.deposits (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  amount_sdg bigint not null check(amount_sdg >= 0),
  balance_sdg bigint not null check(balance_sdg between 0 and amount_sdg),
  created_at timestamptz not null default now()
);
create table public.refunds (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  amount_sdg bigint not null check(amount_sdg > 0),
  reason text not null,
  status text not null default 'pending' check(status in ('pending','approved','paid','rejected')),
  proof_path text,
  created_at timestamptz not null default now()
);
create table public.reconciliations (
  id uuid primary key default gen_random_uuid(),
  uploaded_by uuid not null references public.profiles(id),
  source_file_path text not null,
  total_rows integer not null default 0,
  matched_rows integer not null default 0,
  unmatched_rows integer not null default 0,
  status text not null default 'pending' check(status in ('pending','completed','failed')),
  created_at timestamptz not null default now()
);

create table public.chat_threads (
  id uuid primary key default gen_random_uuid(),
  customer_user_id uuid references public.profiles(id),
  assigned_staff_user_id uuid references public.profiles(id),
  department text not null check(department in ('reception','disputes','finance','stores','couriers','marketing')),
  city_id uuid references public.cities(id),
  status text not null default 'open' check(status in ('open','waiting_human','closed')),
  created_at timestamptz not null default now()
);
create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.chat_threads(id) on delete cascade,
  sender_user_id uuid references public.profiles(id),
  sender_kind text not null check(sender_kind in ('customer','staff','owner','ai','system')),
  body text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid references public.chat_threads(id),
  order_id uuid references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  status text not null default 'open' check(status in ('open','assigned','resolved','closed')),
  created_at timestamptz not null default now()
);
create table public.incidents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  order_id uuid references public.orders(id),
  reason text not null,
  latitude double precision,
  longitude double precision,
  status text not null default 'open' check(status in ('open','acknowledged','resolved')),
  created_at timestamptz not null default now(),
  check(latitude is null or latitude between -90 and 90),
  check(longitude is null or longitude between -180 and 180)
);
create index incidents_open_idx on public.incidents(status,created_at desc);
create table public.admin_alerts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  alert_type text not null,
  message text not null,
  status text not null default 'open' check(status in ('open','acknowledged','resolved')),
  created_at timestamptz not null default now(),
  unique(order_id,alert_type)
);
create index admin_alerts_open_idx on public.admin_alerts(status,created_at desc);
create table public.disputes (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  status text not null default 'open' check(status in ('open','investigating','proposed','resolved','rejected')),
  resolution text,
  created_at timestamptz not null default now()
);
create table public.dispute_events (
  id bigint generated always as identity primary key,
  dispute_id uuid not null references public.disputes(id) on delete cascade,
  actor_user_id uuid references public.profiles(id),
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.complaints (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  details text not null,
  status text not null default 'open',
  created_at timestamptz not null default now()
);
create table public.promos (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  discount_type text not null check(discount_type in ('fixed','percent','free_delivery')),
  value integer not null default 0 check(value >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  max_uses integer,
  uses_count integer not null default 0,
  is_active boolean not null default true
);
create table public.ad_campaigns (
  id uuid primary key default gen_random_uuid(),
  store_id uuid references public.stores(id),
  title text not null,
  placement text not null check(placement in ('home_banner','category_top')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  budget_sdg bigint not null check(budget_sdg >= 0),
  status text not null default 'pending'
);
create table public.badges (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  badge_type text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  is_active boolean not null default true
);
create table public.loyalty_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id),
  order_id uuid references public.orders(id),
  points_delta integer not null,
  reason text not null,
  created_at timestamptz not null default now()
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text not null unique,
  subscription jsonb not null,
  created_at timestamptz not null default now()
);
create table public.settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);
create table public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id),
  action text not null,
  target_type text not null,
  target_id text,
  before_data jsonb,
  after_data jsonb,
  ip_address inet,
  created_at timestamptz not null default now()
);
create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  job_type text not null,
  payload jsonb not null default '{}'::jsonb,
  run_at timestamptz not null,
  attempts integer not null default 0,
  status text not null default 'pending' check(status in ('pending','running','done','failed')),
  created_at timestamptz not null default now()
);
create table public.files (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references public.profiles(id),
  bucket text not null,
  object_path text not null unique,
  mime_type text not null,
  size_bytes bigint not null check(size_bytes > 0),
  purpose text not null check(purpose in ('receipt','identity','licence','prescription','delivery_proof','other')),
  is_private boolean not null default true,
  created_at timestamptz not null default now()
);

-- Deferred integrity constraint: a journal cannot commit unless it has at least two balanced lines.
create or replace function public.check_ledger_journal_balance() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_journal uuid;
  v_count integer;
  v_debits numeric;
  v_credits numeric;
begin
  if tg_table_name='ledger_journals' then v_journal := new.id;
  else v_journal := new.journal_id; end if;
  select count(*),coalesce(sum(debit_sdg),0),coalesce(sum(credit_sdg),0)
    into v_count,v_debits,v_credits
    from public.ledger_lines where journal_id=v_journal;
  if v_count < 2 or v_debits <> v_credits then
    raise exception 'LEDGER_JOURNAL_UNBALANCED';
  end if;
  return null;
end;
$$;
create constraint trigger ledger_journal_must_balance
after insert on public.ledger_journals
deferrable initially deferred for each row execute function public.check_ledger_journal_balance();
create constraint trigger ledger_lines_must_balance
after insert on public.ledger_lines
deferrable initially deferred for each row execute function public.check_ledger_journal_balance();

-- Timestamp maintenance.
create or replace function public.set_updated_at() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin new.updated_at = now(); return new; end; $$;
create trigger profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();
create trigger stores_updated_at before update on public.stores for each row execute function public.set_updated_at();
create trigger orders_updated_at before update on public.orders for each row execute function public.set_updated_at();

-- Append-only records cannot be edited or deleted by ordinary application paths.
create or replace function public.reject_immutable_mutation() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin raise exception 'IMMUTABLE_RECORD'; end; $$;
create trigger order_events_immutable before update or delete on public.order_events for each row execute function public.reject_immutable_mutation();
create trigger audit_logs_immutable before update or delete on public.audit_logs for each row execute function public.reject_immutable_mutation();
create trigger ledger_journals_immutable before update or delete on public.ledger_journals for each row execute function public.reject_immutable_mutation();
create trigger ledger_lines_immutable before update or delete on public.ledger_lines for each row execute function public.reject_immutable_mutation();

-- Only JWT app_metadata is trusted for privileged roles; user_metadata is deliberately never consulted.
create or replace function public.current_app_role() returns text
language sql stable security invoker
set search_path=pg_catalog,auth,public,pg_temp
as $fn$
  select case
    when coalesce(auth.jwt()->'app_metadata'->>'role','customer')='owner'
      and coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then 'owner_unverified'
    else coalesce(auth.jwt()->'app_metadata'->>'role','customer')
  end;
$fn$;

create or replace function public.guard_store_payment_profile() returns trigger
language plpgsql set search_path = public, pg_temp as $fn$
declare v_bank_fields_changed boolean := false;
begin
  if tg_op='INSERT' then
    if new.is_verified and current_user not in ('postgres','supabase_admin')
       and public.current_app_role()<>'owner'
       and coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then
      raise exception 'PAYMENT_PROFILE_REQUIRES_OWNER_VERIFICATION';
    end if;
  else
    v_bank_fields_changed := (new.bank_name,new.account_name,new.account_number,new.transfer_instructions)
       is distinct from (old.bank_name,old.account_name,old.account_number,old.transfer_instructions);
    if v_bank_fields_changed then
      new.is_verified := false;
      new.verified_at := null;
    end if;
    if new.is_verified is distinct from old.is_verified and not v_bank_fields_changed
       and current_user not in ('postgres','supabase_admin')
       and public.current_app_role()<>'owner'
       and coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then
      raise exception 'PAYMENT_PROFILE_VERIFICATION_FORBIDDEN';
    end if;
  end if;
  new.updated_at := now();
  return new;
end; $fn$;
create trigger store_payment_profile_guard before insert or update on public.store_payment_profiles
for each row execute function public.guard_store_payment_profile();

-- Profile bootstrap: role is always customer. User metadata is used only for a display name.
create or replace function public.handle_new_auth_user() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles(id,role,status,display_name,phone_e164)
  values (
    new.id,
    'customer',
    case when new.email_confirmed_at is not null or new.phone_confirmed_at is not null then 'active'::public.account_status else 'pending'::public.account_status end,
    coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''), nullif(new.email,''), nullif(new.phone,''), 'مستخدم'),
    nullif(new.phone,'')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_auth_user() from public, anon, authenticated;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.sync_auth_verification_status() returns trigger
language plpgsql security definer
set search_path=public,pg_temp
as $mishwar$
begin
  if new.email_confirmed_at is not null or new.phone_confirmed_at is not null then
    update public.profiles set status='active'
    where id=new.id and role='customer' and status='pending';
  end if;
  return new;
end;
$mishwar$;
revoke all on function public.sync_auth_verification_status() from public,anon,authenticated;
drop trigger if exists on_auth_user_verified on auth.users;
create trigger on_auth_user_verified after update of email_confirmed_at,phone_confirmed_at on auth.users
for each row execute function public.sync_auth_verification_status();

create or replace function public.prevent_profile_role_change() returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.role <> old.role and current_user not in ('postgres','supabase_admin')
     and public.current_app_role() <> 'owner'
     and coalesce(current_setting('request.jwt.claim.role', true),'') <> 'service_role' then
    raise exception 'ROLE_CHANGE_FORBIDDEN';
  end if;
  return new;
end;
$$;
create trigger profiles_role_guard before update on public.profiles
for each row execute function public.prevent_profile_role_change();

-- Atomic optimistic-lock state transition. The private SECURITY DEFINER function
-- is narrowly scoped, validates the caller and never accepts a client-supplied actor id.
create or replace function private.post_order_delivery_ledger(p_order_id uuid)
returns uuid
language plpgsql security definer
set search_path=pg_catalog,public,private,pg_temp
as $mishwar$
declare
  v_order public.orders;
  v_journal uuid;
  v_receivable bigint;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'DELIVERED' then raise exception 'ORDER_NOT_DELIVERED'; end if;
  select id into v_journal from public.ledger_journals where event_type='ORDER_DELIVERED' and reference_id=p_order_id::text;
  if found then return v_journal; end if;
  v_receivable:=v_order.delivery_fee_sdg+v_order.tip_sdg;
  if v_receivable<=0 then return null; end if;
  insert into public.ledger_journals(event_type,reference_id,description,created_by)
  values('ORDER_DELIVERED',p_order_id::text,'تسوية حصة التوصيل ومستحقات المندوب للطلب '||v_order.order_number,v_order.courier_user_id)
  returning id into v_journal;
  insert into public.ledger_lines(journal_id,account_code,debit_sdg,credit_sdg)
  values
    (v_journal,'STORE_RECEIVABLE',v_receivable,0),
    (v_journal,'PLATFORM_DELIVERY_SHARE',0,v_order.platform_share_sdg),
    (v_journal,'COURIER_PAYABLE',0,v_order.courier_share_sdg+v_order.tip_sdg);
  return v_journal;
end;
$mishwar$;
revoke all on function private.post_order_delivery_ledger(uuid) from public,anon,authenticated;

create or replace function private.require_owner_mfa()
returns void
language plpgsql stable
set search_path=pg_catalog,auth,private,pg_temp
as $mishwar$
begin
  if coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then raise exception 'OWNER_MFA_REQUIRED'; end if;
end;
$mishwar$;
revoke all on function private.require_owner_mfa() from public,anon;
grant execute on function private.require_owner_mfa() to authenticated;

create or replace function private.transition_order(
  p_order_id uuid,
  p_expected_status public.order_status,
  p_next_status public.order_status,
  p_reason text default null
) returns public.orders
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_order public.orders;
  v_actor uuid := auth.uid();
  v_role text := coalesce(auth.jwt() -> 'app_metadata' ->> 'role','customer');
  v_store_owner boolean := false;
  v_staff_allowed boolean := false;
  v_allowed boolean := false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status <> p_expected_status then raise exception 'ORDER_STATE_CONFLICT'; end if;

  select exists(select 1 from public.stores s where s.id=v_order.store_id and s.owner_user_id=v_actor)
    into v_store_owner;
  select exists(
    select 1 from public.staff_permissions p
    where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
      and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id))
  ) into v_staff_allowed;

  v_allowed := case
    when v_role='owner' or (v_role='staff' and v_staff_allowed) then
      case p_expected_status
        when 'PLACED' then p_next_status in ('ACCEPTED','REJECTED','CANCELLED','EXPIRED')
        when 'ACCEPTED' then p_next_status in ('PREPARING','CANCELLED')
        when 'PREPARING' then p_next_status in ('READY','CANCELLED')
        when 'READY' then p_next_status in ('ASSIGNED','CANCELLED')
        when 'ASSIGNED' then p_next_status in ('PICKED_UP','CANCELLED')
        when 'PICKED_UP' then p_next_status='ON_THE_WAY'
        when 'ON_THE_WAY' then p_next_status='DELIVERED'
        else false end
    when v_store_owner then
      (p_expected_status='PLACED' and p_next_status in ('ACCEPTED','REJECTED'))
      or (p_expected_status='ACCEPTED' and p_next_status='PREPARING')
      or (p_expected_status='PREPARING' and p_next_status='READY')
    when v_order.courier_user_id=v_actor then
      (p_expected_status='ASSIGNED' and p_next_status='PICKED_UP')
      or (p_expected_status='PICKED_UP' and p_next_status='ON_THE_WAY')
      or (p_expected_status='ON_THE_WAY' and p_next_status='DELIVERED' and v_order.handover_verified_at is not null)
    when v_order.customer_user_id=v_actor then
      (p_expected_status='PLACED' and p_next_status='CANCELLED')
    else false end;

  if not v_allowed then raise exception 'ORDER_TRANSITION_FORBIDDEN'; end if;
  if p_expected_status='PLACED' and p_next_status='ACCEPTED' and v_order.payment_status <> 'verified'
  then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
  if p_next_status='DELIVERED' and v_order.handover_verified_at is null
  then raise exception 'HANDOVER_QR_REQUIRED'; end if;

  update public.orders set status=p_next_status
   where id=p_order_id and status=p_expected_status returning * into v_order;
  if not found then raise exception 'ORDER_STATE_CONFLICT'; end if;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
   values(p_order_id,p_expected_status,p_next_status,v_actor,p_reason);
  if p_next_status='DELIVERED' then perform private.post_order_delivery_ledger(p_order_id); end if;
  return v_order;
end;
$$;
revoke all on function private.transition_order(uuid,public.order_status,public.order_status,text) from public, anon;
grant execute on function private.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

-- Verify the one-time handover code. Five invalid attempts mark the order for review.
create or replace function private.verify_order_handover(p_order_id uuid,p_code text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_order public.orders;
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_code is null or p_code !~ '^[0-9]{4}$' then raise exception 'INVALID_HANDOVER_CODE'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.courier_user_id is distinct from v_actor or v_order.status <> 'ON_THE_WAY'
  then raise exception 'HANDOVER_FORBIDDEN'; end if;
  if v_order.handover_verified_at is not null then return true; end if;
  if v_order.handover_attempts >= 5 then raise exception 'HANDOVER_LOCKED'; end if;
  if v_order.handover_code_hash is null or v_order.handover_code_hash <> encode(digest(p_code,'sha256'),'hex') then
    update public.orders set handover_attempts=handover_attempts+1,
      needs_review=(handover_attempts+1 >= 5) where id=p_order_id;
    return false;
  end if;
  update public.orders set handover_verified_at=now() where id=p_order_id;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
    values(p_order_id,'ON_THE_WAY','ON_THE_WAY',v_actor,'QR/OTP handover verified');
  return true;
end;
$$;
revoke all on function private.verify_order_handover(uuid,text) from public, anon;
grant execute on function private.verify_order_handover(uuid,text) to authenticated;

-- Server-side store checkout. Prices and delivery shares are recalculated from trusted database rows.
create or replace function private.create_store_order(
  p_store_id uuid,
  p_address_id uuid,
  p_items jsonb,
  p_tip_sdg bigint,
  p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_store public.stores;
  v_payment public.store_payment_profiles;
  v_address public.addresses;
  v_city public.cities;
  v_item record;
  v_price bigint;
  v_name text;
  v_subtotal bigint := 0;
  v_minimum bigint := 0;
  v_straight_km double precision;
  v_distance_km numeric(6,1);
  v_fee bigint;
  v_courier_percent integer;
  v_courier_share bigint;
  v_platform_share bigint;
  v_total bigint;
  v_code_bytes bytea;
  v_code_int integer;
  v_code text;
  v_order public.orders;
  v_existing public.orders;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.role='customer' and p.status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_tip_sdg is null or p_tip_sdg < 0 or p_tip_sdg > 100000000 then raise exception 'INVALID_TIP'; end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) < 8 or length(p_idempotency_key) > 120 then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'INVALID_ORDER_ITEMS';
  end if;

  select * into v_existing from public.orders
    where customer_user_id=v_actor and idempotency_key=p_idempotency_key for update;
  if found then
    v_code := null;
    if v_existing.status not in ('DELIVERED','REJECTED','CANCELLED','EXPIRED')
       and v_existing.handover_verified_at is null then
      v_code_bytes := gen_random_bytes(4);
      v_code_int := 1000 + mod(
        get_byte(v_code_bytes,0)::bigint*16777216 +
        get_byte(v_code_bytes,1)::bigint*65536 +
        get_byte(v_code_bytes,2)::bigint*256 +
        get_byte(v_code_bytes,3)::bigint, 9000
      )::integer;
      v_code := lpad(v_code_int::text,4,'0');
      update public.orders set handover_code_hash=encode(digest(v_code,'sha256'),'hex'),handover_attempts=0
       where id=v_existing.id;
    end if;
    return jsonb_build_object(
      'order_id',v_existing.id,'order_number',v_existing.order_number,'replayed',true,
      'handover_code',v_code,'items_subtotal_sdg',v_existing.items_subtotal_sdg,
      'delivery_fee_sdg',v_existing.delivery_fee_sdg,'tip_sdg',v_existing.tip_sdg,
      'total_sdg',v_existing.total_sdg,'courier_percent',v_existing.courier_percent,
      'courier_share_sdg',v_existing.courier_share_sdg,'platform_share_sdg',v_existing.platform_share_sdg
    );
  end if;

  select * into v_store from public.stores
    where id=p_store_id and status='approved' and is_open=true and is_demo=false for share;
  if not found then raise exception 'STORE_NOT_AVAILABLE'; end if;
  select * into v_payment from public.store_payment_profiles where store_id=v_store.id and is_verified=true;
  if not found or coalesce(trim(v_payment.bank_name),'')='' or coalesce(trim(v_payment.account_number),'')='' then
    raise exception 'STORE_PAYMENT_DETAILS_MISSING';
  end if;
  select * into v_address from public.addresses where id=p_address_id and user_id=v_actor;
  if not found then raise exception 'ADDRESS_NOT_FOUND'; end if;
  select * into v_city from public.cities where id=v_store.city_id and is_active=true;
  if not found then raise exception 'CITY_NOT_AVAILABLE'; end if;
  if v_store.latitude is null or v_store.longitude is null then raise exception 'STORE_LOCATION_UNAVAILABLE'; end if;

  for v_item in
    select * from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  loop
    if v_item.product_id is null or v_item.quantity is null or v_item.quantity < 1 or v_item.quantity > 100 then
      raise exception 'INVALID_ORDER_ITEM';
    end if;
    select p.price_sdg,p.name_ar into v_price,v_name
      from public.products p
      where p.id=v_item.product_id and p.store_id=p_store_id and p.is_available=true and p.is_demo=false;
    if not found then raise exception 'PRODUCT_NOT_AVAILABLE'; end if;
    v_subtotal := v_subtotal + v_price * v_item.quantity;
  end loop;

  v_minimum := greatest(v_store.minimum_order_sdg,v_city.minimum_order_sdg);
  if v_subtotal < v_minimum then raise exception 'MINIMUM_ORDER_NOT_MET'; end if;

  v_straight_km := 6371.0 * acos(least(1.0,greatest(-1.0,
    sin(radians(v_store.latitude))*sin(radians(v_address.latitude)) +
    cos(radians(v_store.latitude))*cos(radians(v_address.latitude)) *
    cos(radians(v_store.longitude-v_address.longitude))
  )));
  v_distance_km := round((v_straight_km * 1.3)::numeric,1);
  if v_distance_km > 25 then raise exception 'MAX_DELIVERY_DISTANCE_EXCEEDED'; end if;

  if v_distance_km <= 3 then v_fee:=10000;
  elsif v_distance_km <= 5 then v_fee:=15000;
  elsif v_distance_km <= 8 then v_fee:=22000;
  elsif v_distance_km <= 12 then v_fee:=27000;
  elsif v_distance_km <= 15 then v_fee:=32000;
  else v_fee:=32000 + ceil(v_distance_km-15)::bigint*3000;
  end if;
  if v_distance_km <= 5 then v_courier_percent:=40;
  elsif v_distance_km <= 12 then v_courier_percent:=50;
  else v_courier_percent:=60;
  end if;
  v_courier_share := (v_fee * v_courier_percent) / 100;
  v_platform_share := v_fee - v_courier_share;
  v_total := v_subtotal + v_fee + p_tip_sdg;

  v_code_bytes := gen_random_bytes(4);
  v_code_int := 1000 + mod(
    get_byte(v_code_bytes,0)::bigint*16777216 +
    get_byte(v_code_bytes,1)::bigint*65536 +
    get_byte(v_code_bytes,2)::bigint*256 +
    get_byte(v_code_bytes,3)::bigint, 9000
  )::integer;
  v_code := lpad(v_code_int::text,4,'0');

  insert into public.orders(
    customer_user_id,store_id,city_id,address_id,delivery_address_snapshot,store_name_snapshot,order_type,status,payment_status,payment_details_snapshot,
    items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,courier_percent,
    courier_share_sdg,platform_share_sdg,distance_km,handover_code_hash,idempotency_key
  ) values (
    v_actor,v_store.id,v_store.city_id,v_address.id,
    jsonb_build_object('label',v_address.label,'address_text',v_address.address_text,'building',v_address.building,'floor',v_address.floor,'notes',v_address.notes,'latitude',v_address.latitude,'longitude',v_address.longitude),
    v_store.name,'store','PLACED','pending',jsonb_build_object('bank_name',v_payment.bank_name,'account_name',v_payment.account_name,'account_number',v_payment.account_number,'instructions',v_payment.transfer_instructions),
    v_subtotal,v_fee,p_tip_sdg,v_total,v_courier_percent,
    v_courier_share,v_platform_share,v_distance_km,encode(digest(v_code,'sha256'),'hex'),p_idempotency_key
  ) returning * into v_order;

  for v_item in
    select * from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  loop
    select p.price_sdg,p.name_ar into v_price,v_name
      from public.products p
      where p.id=v_item.product_id and p.store_id=p_store_id and p.is_available=true and p.is_demo=false;
    insert into public.order_items(order_id,product_id,product_name_snapshot,quantity,unit_price_sdg,line_total_sdg)
    values(v_order.id,v_item.product_id,v_name,v_item.quantity,v_price,v_price*v_item.quantity);
  end loop;

  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,null,'PLACED',v_actor,'Customer checkout');
  return jsonb_build_object(
    'order_id',v_order.id,'order_number',v_order.order_number,'replayed',false,
    'handover_code',v_code,'distance_km',v_distance_km,'items_subtotal_sdg',v_subtotal,
    'delivery_fee_sdg',v_fee,'tip_sdg',p_tip_sdg,'total_sdg',v_total,
    'courier_percent',v_courier_percent,'courier_share_sdg',v_courier_share,
    'platform_share_sdg',v_platform_share,'payment_status','pending',
    'payment_details',jsonb_build_object('bank_name',v_payment.bank_name,'account_name',v_payment.account_name,'account_number',v_payment.account_number,'instructions',v_payment.transfer_instructions)
  );
end;
$$;
revoke all on function private.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function private.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

-- Receipt registration and merchant payment verification are atomic and audited.
create or replace function private.register_receipt(
  p_order_id uuid,p_private_path text,p_sha256_hash text,p_transaction_reference text,p_amount_sdg bigint
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,storage,pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
  v_order public.orders;
  v_receipt_id uuid;
  v_strikes integer;
  v_blocked boolean := false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_private_path is null or p_private_path not like v_actor::text||'/'||p_order_id::text||'/%' then raise exception 'INVALID_RECEIPT_PATH'; end if;
  if p_sha256_hash is null or length(p_sha256_hash)<>64 or lower(p_sha256_hash) ~ '[^0-9a-f]' then raise exception 'INVALID_RECEIPT_HASH'; end if;
  if p_transaction_reference is null or length(trim(p_transaction_reference)) not between 3 and 120 then raise exception 'INVALID_TRANSACTION_REFERENCE'; end if;
  if p_amount_sdg is null or p_amount_sdg<=0 then raise exception 'INVALID_RECEIPT_AMOUNT'; end if;
  if not exists(select 1 from storage.objects o where o.bucket_id='mishwar-private' and o.name=p_private_path) then raise exception 'RECEIPT_FILE_NOT_FOUND'; end if;

  select * into v_order from public.orders where id=p_order_id and customer_user_id=v_actor for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status<>'PLACED' or v_order.payment_status not in ('pending','rejected') then raise exception 'ORDER_NOT_AWAITING_PAYMENT'; end if;
  if p_amount_sdg<>v_order.total_sdg then raise exception 'RECEIPT_AMOUNT_MISMATCH'; end if;

  begin
    insert into public.receipts(order_id,uploaded_by,private_path,sha256_hash,transaction_reference,amount_sdg)
    values(p_order_id,v_actor,p_private_path,lower(p_sha256_hash),trim(p_transaction_reference),p_amount_sdg)
    returning id into v_receipt_id;
  exception when unique_violation then
    insert into public.fraud_events(user_id,event_type,severity,details)
    values(v_actor,'DUPLICATE_RECEIPT','critical',jsonb_build_object('order_id',p_order_id,'transaction_reference',p_transaction_reference,'sha256_hash',lower(p_sha256_hash)));
    select count(*) into v_strikes from public.fraud_events
      where user_id=v_actor and event_type='DUPLICATE_RECEIPT' and created_at>now()-interval '30 days';
    if v_strikes>=3 then update public.profiles set status='blocked' where id=v_actor; v_blocked:=true; end if;
    insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
    values(v_actor,'DUPLICATE_RECEIPT_REJECTED','order',p_order_id::text,jsonb_build_object('strikes',v_strikes,'blocked',v_blocked));
    return jsonb_build_object('accepted',false,'reason','DUPLICATE_RECEIPT','strikes',v_strikes,'blocked',v_blocked);
  end;

  if v_order.payment_status='rejected' then update public.orders set payment_status='pending' where id=p_order_id; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'RECEIPT_UPLOADED','order',p_order_id::text,jsonb_build_object('receipt_id',v_receipt_id,'amount_sdg',p_amount_sdg));
  return jsonb_build_object('accepted',true,'receipt_id',v_receipt_id,'verification_status','pending');
end;
$mishwar$;

create or replace function private.verify_order_payment(
  p_order_id uuid,p_receipt_id uuid,p_decision text,p_reason text default null
) returns public.orders
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_receipt public.receipts;
  v_store_owner boolean:=false;
  v_staff_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_decision not in ('verified','rejected') then raise exception 'INVALID_PAYMENT_DECISION'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  select exists(select 1 from public.stores s where s.id=v_order.store_id and s.owner_user_id=v_actor) into v_store_owner;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area in ('finance','orders') and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id))) into v_staff_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not v_store_owner and not (v_role='staff' and v_staff_allowed) then raise exception 'PAYMENT_VERIFICATION_FORBIDDEN'; end if;
  if v_order.status<>'PLACED' or v_order.payment_status not in ('pending','rejected') then raise exception 'ORDER_NOT_AWAITING_PAYMENT'; end if;
  select * into v_receipt from public.receipts where id=p_receipt_id and order_id=p_order_id and verification_status='pending' for update;
  if not found then raise exception 'RECEIPT_NOT_FOUND'; end if;

  update public.receipts set verification_status=p_decision where id=p_receipt_id;
  update public.orders set payment_status=p_decision::public.payment_status where id=p_order_id returning * into v_order;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(p_order_id,v_order.status,v_order.status,v_actor,'Payment '||p_decision||coalesce(': '||left(p_reason,300),''));
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,before_data,after_data)
  values(v_actor,'PAYMENT_'||upper(p_decision),'order',p_order_id::text,
    jsonb_build_object('payment_status',v_receipt.verification_status),
    jsonb_build_object('payment_status',p_decision,'receipt_id',p_receipt_id,'reason',left(p_reason,300)));
  return v_order;
end;
$mishwar$;

create or replace function private.verify_store_payment_profile(p_store_id uuid)
returns boolean
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or coalesce(auth.jwt()->'app_metadata'->>'role','')<>'owner'
     or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='owner' and p.status='active') then raise exception 'OWNER_REQUIRED'; end if;
  perform private.require_owner_mfa();
  update public.store_payment_profiles set is_verified=true,verified_at=now() where store_id=p_store_id;
  if not found then raise exception 'PAYMENT_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'STORE_PAYMENT_PROFILE_VERIFIED','store',p_store_id::text,jsonb_build_object('verified',true));
  return true;
end;
$mishwar$;

revoke all on function private.register_receipt(uuid,text,text,text,bigint) from public,anon;
grant execute on function private.register_receipt(uuid,text,text,text,bigint) to authenticated;
revoke all on function private.verify_order_payment(uuid,uuid,text,text) from public,anon;
grant execute on function private.verify_order_payment(uuid,uuid,text,text) to authenticated;
revoke all on function private.verify_store_payment_profile(uuid) from public,anon;
grant execute on function private.verify_store_payment_profile(uuid) to authenticated;

create or replace function public.register_receipt(
 p_order_id uuid,p_private_path text,p_sha256_hash text,p_transaction_reference text,p_amount_sdg bigint
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.register_receipt(p_order_id,p_private_path,p_sha256_hash,p_transaction_reference,p_amount_sdg); $mishwar$;
revoke all on function public.register_receipt(uuid,text,text,text,bigint) from public,anon;
grant execute on function public.register_receipt(uuid,text,text,text,bigint) to authenticated;

create or replace function public.verify_order_payment(
 p_order_id uuid,p_receipt_id uuid,p_decision text,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_payment(p_order_id,p_receipt_id,p_decision,p_reason); $mishwar$;
revoke all on function public.verify_order_payment(uuid,uuid,text,text) from public,anon;
grant execute on function public.verify_order_payment(uuid,uuid,text,text) to authenticated;

create or replace function public.verify_store_payment_profile(p_store_id uuid)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_store_payment_profile(p_store_id); $mishwar$;
revoke all on function public.verify_store_payment_profile(uuid) from public,anon;
grant execute on function public.verify_store_payment_profile(uuid) to authenticated;

create or replace function private.bind_courier_device(p_fingerprint_hash text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_device public.courier_devices;
  v_request public.courier_device_requests;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active') then raise exception 'COURIER_NOT_ACTIVE'; end if;
  if p_fingerprint_hash is null or p_fingerprint_hash !~ '^[0-9a-f]{64}
returns boolean language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='courier' and p.status='active') then raise exception 'COURIER_NOT_ACTIVE'; end if;
  if p_online and not exists(select 1 from public.courier_profiles cp join public.courier_devices cd on cd.courier_user_id=cp.user_id where cp.user_id=v_actor and cp.approval_status='approved' and cp.city_id is not null and cp.last_location_at>=now()-interval '3 minutes' and cd.approved_at is not null) then raise exception 'COURIER_LOCATION_REQUIRED'; end if;
  update public.courier_profiles set is_online=p_online where user_id=v_actor;
  if not found then raise exception 'COURIER_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,case when p_online then 'COURIER_ONLINE' else 'COURIER_OFFLINE' end,'courier',v_actor::text,jsonb_build_object('is_online',p_online));
  return p_online;
end;
$mishwar$;
revoke all on function private.set_courier_online(boolean) from public,anon;
grant execute on function private.set_courier_online(boolean) to authenticated;

create or replace function private.dispatch_next_courier(p_order_id uuid)
returns public.offers
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_order public.orders;
  v_offer public.offers;
  v_courier uuid;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then return null; end if;
  if exists(select 1 from public.offers f where f.order_id=p_order_id and f.status='offered' and f.expires_at>now()) then return null; end if;

  select cp.user_id into v_courier
  from public.courier_profiles cp
  join public.profiles p on p.id=cp.user_id and p.status='active' and p.role='courier'
  join public.stores st on st.id=v_order.store_id
  join lateral (
    select cl.latitude,cl.longitude,cl.recorded_at
    from public.courier_locations cl where cl.courier_user_id=cp.user_id
    order by cl.recorded_at desc limit 1
  ) loc on true
  where cp.city_id=v_order.city_id
    and cp.approval_status='approved'
    and cp.is_online=true
    and exists(select 1 from public.courier_devices cd where cd.courier_user_id=cp.user_id and cd.approved_at is not null)
    and cp.last_location_at>=now()-interval '3 minutes'
    and loc.recorded_at>=now()-interval '3 minutes'
    and 6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    ))<=25
    and st.latitude is not null and st.longitude is not null
    and not exists(select 1 from public.orders active
      where active.courier_user_id=cp.user_id and active.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY'))
    and not exists(select 1 from public.offers previous
      where previous.order_id=p_order_id and previous.courier_user_id=cp.user_id)
  order by
    6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    )),
    (select count(*) from public.orders done where done.courier_user_id=cp.user_id and done.status='DELIVERED' and done.created_at>=now()-interval '7 days'),
    cp.created_at
  limit 1;

  if v_courier is null then
    if v_order.updated_at<=now()-interval '10 minutes' then
      insert into public.admin_alerts(order_id,alert_type,message)
      values(p_order_id,'NO_COURIER_ACCEPTED','لم يقبل أي مندوب الطلب خلال 10 دقائق؛ يلزم تدخل الإدارة.')
      on conflict(order_id,alert_type) do nothing;
    end if;
    return null;
  end if;

  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,v_courier,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'AUTO_DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',v_courier));
  return v_offer;
end;
$mishwar$;
revoke all on function private.dispatch_next_courier(uuid) from public,anon,authenticated;

create or replace function private.expire_dispatch_offers()
returns integer
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order uuid;
  v_count integer:=0;
  v_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role not in ('owner','courier') and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;

  for v_order in
    select distinct f.order_id from public.offers f join public.orders o on o.id=f.order_id where f.status='offered' and f.expires_at<=now()
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
  loop
    update public.offers set status='expired',responded_at=now()
    where order_id=v_order and status='offered' and expires_at<=now();
    v_count:=v_count+1;
    perform private.dispatch_next_courier(v_order);
  end loop;

  for v_order in
    select o.id from public.orders o
    where o.status='READY' and o.courier_user_id is null
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
      and not exists(select 1 from public.offers f where f.order_id=o.id and f.status='offered' and f.expires_at>now())
  loop
    perform private.dispatch_next_courier(v_order);
  end loop;
  return v_count;
end;
$mishwar$;
revoke all on function private.expire_dispatch_offers() from public,anon;
grant execute on function private.expire_dispatch_offers() to authenticated;

create or replace function private.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_offer public.offers;
  v_allowed boolean:=false;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=(select city_id from public.orders where id=p_order_id)))) into v_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_NOT_READY_FOR_DISPATCH'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=p_courier_user_id and p.role='courier' and p.status='active' and cp.approval_status='approved' and cp.is_online=true) then
    raise exception 'COURIER_NOT_AVAILABLE';
  end if;
  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,p_courier_user_id,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',p_courier_user_id));
  return v_offer;
end;
$mishwar$;
revoke all on function private.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function private.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function private.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_offer public.offers;
  v_order public.orders;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_decision not in ('accepted','declined') then raise exception 'INVALID_OFFER_DECISION'; end if;
  select * into v_offer from public.offers where id=p_offer_id and courier_user_id=v_actor for update;
  if not found then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status<>'offered' then raise exception 'OFFER_ALREADY_RESPONDED'; end if;
  if v_offer.expires_at<=now() then
    update public.offers set status='expired',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'reason','OFFER_EXPIRED');
  end if;
  if p_decision='declined' then
    update public.offers set status='declined',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'offer_id',p_offer_id);
  end if;
  select * into v_order from public.orders where id=v_offer.order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_ALREADY_ASSIGNED'; end if;
  update public.orders set courier_user_id=v_actor,status='ASSIGNED' where id=v_order.id returning * into v_order;
  update public.offers set status='accepted',responded_at=now() where id=p_offer_id;
  update public.offers set status='expired',responded_at=now() where order_id=v_order.id and id<>p_offer_id and status='offered';
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,'READY','ASSIGNED',v_actor,'Courier accepted dispatch offer');
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_ACCEPTED','order',v_order.id::text,jsonb_build_object('offer_id',p_offer_id));
  return jsonb_build_object('accepted',true,'order_id',v_order.id,'status',v_order.status);
end;
$mishwar$;
revoke all on function private.respond_to_offer(uuid,text) from public,anon;
grant execute on function private.respond_to_offer(uuid,text) to authenticated;

create or replace function private.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid(); v_incident uuid; v_active_order uuid;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_reason is null or length(trim(p_reason))<3 then raise exception 'INCIDENT_REASON_REQUIRED'; end if;
  if p_order_id is not null and not exists(select 1 from public.orders o where o.id=p_order_id and o.courier_user_id=v_actor and o.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY')) then raise exception 'INCIDENT_ORDER_NOT_ASSIGNED'; end if;
  if p_order_id is null then select id into v_active_order from public.orders where courier_user_id=v_actor and status in ('ASSIGNED','PICKED_UP','ON_THE_WAY') order by updated_at desc limit 1; end if;
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.incidents(user_id,order_id,reason,latitude,longitude)
  values(v_actor,coalesce(p_order_id,v_active_order),left(trim(p_reason),500),p_latitude,p_longitude) returning id into v_incident;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_EMERGENCY_REPORTED','incident',v_incident::text,jsonb_build_object('order_id',p_order_id));
  return v_incident;
end;
$mishwar$;
revoke all on function private.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function private.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.bind_courier_device(p_fingerprint_hash text)
returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.bind_courier_device(p_fingerprint_hash); $mishwar$;
revoke all on function public.bind_courier_device(text) from public,anon;
grant execute on function public.bind_courier_device(text) to authenticated;

create or replace function public.approve_courier_device(p_request_id uuid)
returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.approve_courier_device(p_request_id); $mishwar$;
revoke all on function public.approve_courier_device(uuid) from public,anon;
grant execute on function public.approve_courier_device(uuid) to authenticated;

create or replace function public.set_courier_online(p_online boolean)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.set_courier_online(p_online); $mishwar$;
revoke all on function public.set_courier_online(boolean) from public,anon;
grant execute on function public.set_courier_online(boolean) to authenticated;

create or replace function public.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_dispatch_offer(p_order_id,p_courier_user_id); $mishwar$;
revoke all on function public.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function public.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function public.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.respond_to_offer(p_offer_id,p_decision); $mishwar$;
revoke all on function public.respond_to_offer(uuid,text) from public,anon;
grant execute on function public.respond_to_offer(uuid,text) to authenticated;

create or replace function public.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.record_courier_emergency(p_reason,p_order_id,p_latitude,p_longitude); $mishwar$;
revoke all on function public.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function public.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.dispatch_next_courier(p_order_id uuid)
returns public.offers language plpgsql security invoker
set search_path=public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_allowed boolean:=false;
  v_offer public.offers;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  v_offer:=private.dispatch_next_courier(p_order_id);
  return v_offer;
end;
$mishwar$;
revoke all on function public.dispatch_next_courier(uuid) from public,anon;
grant execute on function public.dispatch_next_courier(uuid) to authenticated;

create or replace function public.expire_dispatch_offers()
returns integer language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.expire_dispatch_offers(); $mishwar$;
revoke all on function public.expire_dispatch_offers() from public,anon;
grant execute on function public.expire_dispatch_offers() to authenticated;

-- Public, invoker-rights RPC wrappers for core order operations.
create or replace function public.create_store_order(
 p_store_id uuid,p_address_id uuid,p_items jsonb,p_tip_sdg bigint,p_idempotency_key text
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_store_order(p_store_id,p_address_id,p_items,p_tip_sdg,p_idempotency_key); $mishwar$;
revoke all on function public.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function public.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

create or replace function public.transition_order(
 p_order_id uuid,p_expected_status public.order_status,p_next_status public.order_status,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.transition_order(p_order_id,p_expected_status,p_next_status,p_reason); $mishwar$;
revoke all on function public.transition_order(uuid,public.order_status,public.order_status,text) from public,anon;
grant execute on function public.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

create or replace function public.verify_order_handover(p_order_id uuid,p_code text)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_handover(p_order_id,p_code); $mishwar$;
revoke all on function public.verify_order_handover(uuid,text) from public,anon;
grant execute on function public.verify_order_handover(uuid,text) to authenticated;

-- Private receipt bucket. Object names are user_id/order_id/filename.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('mishwar-private','mishwar-private',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
grant usage on schema storage to authenticated;
grant select,insert,delete on storage.objects to authenticated;
grant select on storage.buckets to authenticated;
create policy mishwar_receipt_upload on storage.objects for insert to authenticated
with check(bucket_id='mishwar-private'
  and (storage.foldername(name))[1]=auth.uid()::text
  and exists(select 1 from public.orders o where o.id=((storage.foldername(name))[2])::uuid
    and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy mishwar_receipt_customer_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and exists(select 1 from public.receipts r
  where r.private_path=name and r.uploaded_by=auth.uid()));
create policy mishwar_receipt_merchant_read on storage.objects for select to authenticated
using (
  bucket_id='mishwar-private'
  and (
    exists (
      select 1 from public.receipts r
      join public.orders o on o.id=r.order_id
      join public.stores st on st.id=o.store_id
      where r.private_path=name and st.owner_user_id=auth.uid()
    )
    or (
      public.current_app_role()='staff'
      and exists (
        select 1 from public.staff_permissions p
        where p.staff_user_id=auth.uid()
          and p.area in ('finance','orders')
          and p.can_manage=true
      )
      and exists (
        select 1 from public.receipts r
        join public.orders o on o.id=r.order_id
        where r.private_path=name
          and (
            not exists (select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
            or exists (
              select 1 from public.staff_cities sc
              where sc.staff_user_id=auth.uid() and sc.city_id=o.city_id
            )
          )
      )
    )
  )
);
create policy mishwar_receipt_owner_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and public.current_app_role()='owner');
create policy mishwar_receipt_customer_delete_unregistered on storage.objects for delete to authenticated
using(bucket_id='mishwar-private' and (storage.foldername(name))[1]=auth.uid()::text
  and not exists(select 1 from public.receipts r where r.private_path=name));

-- RLS on every public table. New Supabase projects may not expose tables by default;
-- explicit grants below are intentional and paired with policies.
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','owner_auth','staff_permissions','staff_cities','staff_desks','cities','stores','store_hours','store_payment_profiles','incidents',
    'categories','products','option_groups','options','addresses','courier_profiles','courier_devices',
    'courier_locations','orders','order_items','order_events','offers','ratings','receipts','fraud_events',
    'ledger_accounts','ledger_journals','ledger_lines','statements','statement_payments','payouts','deposits',
    'refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events',
    'complaints','promos','ad_campaigns','badges','loyalty_ledger','notifications','push_subscriptions',
    'settings','audit_logs','jobs','files'
  ] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end; $$;

create policy profiles_read_self_or_owner on public.profiles for select to authenticated
using (id=auth.uid() or public.current_app_role()='owner');
create policy profiles_update_self on public.profiles for update to authenticated
using (id=auth.uid()) with check (id=auth.uid());
create policy profiles_owner_all on public.profiles for all to authenticated
using (public.current_app_role()='owner') with check (public.current_app_role()='owner');
create policy owner_all_staff_permissions on public.staff_permissions for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_staff_cities on public.staff_cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_cities_self_read on public.staff_cities for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_staff_desks on public.staff_desks for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_desks_self_read on public.staff_desks for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_owner_auth on public.owner_auth for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy stores_merchant_insert on public.stores for insert to authenticated with check(owner_user_id=auth.uid() and status='pending' and is_demo=false);
create policy stores_merchant_update on public.stores for update to authenticated using(owner_user_id=auth.uid() and status='pending') with check(owner_user_id=auth.uid() and status='pending');
create policy owner_all_cities on public.cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy cities_public_read on public.cities for select to anon,authenticated using (is_active);
create policy stores_public_read on public.stores for select to anon,authenticated using (status='approved' and is_open and is_demo=false);
create policy stores_owner_read on public.stores for select to authenticated using (owner_user_id=auth.uid() or public.current_app_role()='owner');
create policy stores_owner_all on public.stores for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy store_payment_profile_merchant_read on public.store_payment_profiles for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_insert on public.store_payment_profiles for insert to authenticated with check(not is_verified and exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_update on public.store_payment_profiles for update to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy categories_public_read on public.categories for select to anon,authenticated using (is_active);
create policy categories_merchant_all on public.categories for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy products_public_read on public.products for select to anon,authenticated
using (is_available and is_demo=false and exists(select 1 from public.stores s where s.id=store_id and s.status='approved' and s.is_open and s.is_demo=false));
create policy products_merchant_all on public.products for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_hours_merchant_all on public.store_hours for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy option_groups_merchant_all on public.option_groups for all to authenticated using(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid()));
create policy options_merchant_all on public.options for all to authenticated using(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid()));
create policy addresses_self_all on public.addresses for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy orders_customer_read on public.orders for select to authenticated using(customer_user_id=auth.uid());
create policy orders_customer_insert on public.orders for insert to authenticated with check(customer_user_id=auth.uid() and status='PLACED' and payment_status='pending');
create policy orders_owner_read on public.orders for select to authenticated using(public.current_app_role()='owner');
create policy orders_store_read on public.orders for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy orders_courier_read on public.orders for select to authenticated using(courier_user_id=auth.uid());
create policy orders_offer_read on public.orders for select to authenticated using(exists(select 1 from public.offers f where f.order_id=id and f.courier_user_id=auth.uid() and f.status='offered'));
create policy order_items_read on public.order_items for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy order_items_customer_insert on public.order_items for insert to authenticated with check(exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy order_events_read on public.order_events for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy courier_profile_self_read on public.courier_profiles for select to authenticated using(user_id=auth.uid() or public.current_app_role()='owner');
create policy courier_profile_staff_read on public.courier_profiles for select to authenticated using(
  public.current_app_role()='staff' and exists(select 1 from public.staff_permissions p where p.staff_user_id=auth.uid() and p.area='couriers' and (p.can_view or p.can_manage))
  and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
    or exists(select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid() and sc.city_id=city_id))
);
create policy courier_profile_self_insert on public.courier_profiles for insert to authenticated with check(user_id=auth.uid() and approval_status='pending');
create policy courier_profile_self_update on public.courier_profiles for update to authenticated using(user_id=auth.uid() and approval_status='pending') with check(user_id=auth.uid() and approval_status='pending');
create policy courier_locations_self_insert on public.courier_locations for insert to authenticated with check(courier_user_id=auth.uid() and exists(select 1 from public.courier_profiles cp where cp.user_id=auth.uid() and cp.approval_status='approved'));
create policy offers_self_read on public.offers for select to authenticated using(courier_user_id=auth.uid());
create policy incidents_self_read on public.incidents for select to authenticated using(user_id=auth.uid());
create policy admin_alerts_staff_read on public.admin_alerts for select to authenticated using(
  public.current_app_role()='staff' and exists(select 1 from public.staff_permissions p where p.staff_user_id=auth.uid() and p.area='orders' and (p.can_view or p.can_manage))
  and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
    or exists(select 1 from public.staff_cities sc join public.orders o on o.city_id=sc.city_id where sc.staff_user_id=auth.uid() and o.id=order_id))
);
create policy payouts_self_read on public.payouts for select to authenticated using(courier_user_id=auth.uid());
create policy statements_merchant_read on public.statements for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy statement_payments_merchant_read on public.statement_payments for select to authenticated using(exists(select 1 from public.statements st join public.stores s on s.id=st.store_id where st.id=statement_id and s.owner_user_id=auth.uid()));
create policy notifications_self on public.notifications for select to authenticated using(user_id=auth.uid());
create policy notifications_self_update on public.notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy loyalty_self_read on public.loyalty_ledger for select to authenticated using(user_id=auth.uid());
create policy receipts_customer_read on public.receipts for select to authenticated using(uploaded_by=auth.uid());
create policy receipts_merchant_read on public.receipts for select to authenticated using(exists(select 1 from public.orders o join public.stores s on s.id=o.store_id where o.id=order_id and s.owner_user_id=auth.uid()));
create policy receipts_customer_insert on public.receipts for insert to authenticated with check(uploaded_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.payment_status='pending'));
create policy chat_threads_participant_read on public.chat_threads for select to authenticated using(customer_user_id=auth.uid() or assigned_staff_user_id=auth.uid());
create policy chat_threads_customer_insert on public.chat_threads for insert to authenticated with check(customer_user_id=auth.uid());
create policy chat_messages_participant_read on public.chat_messages for select to authenticated using(exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid())));
create policy chat_messages_participant_insert on public.chat_messages for insert to authenticated with check(sender_user_id=auth.uid() and sender_kind in ('customer','staff') and exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid()) and t.status<>'closed'));
create policy support_tickets_self_read on public.support_tickets for select to authenticated using(opened_by=auth.uid());
create policy support_tickets_self_insert on public.support_tickets for insert to authenticated with check(opened_by=auth.uid());
create policy disputes_self_read on public.disputes for select to authenticated using(opened_by=auth.uid());
create policy disputes_self_insert on public.disputes for insert to authenticated with check(opened_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid()));
create policy staff_permissions_self_read on public.staff_permissions for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_settings on public.settings for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_audit on public.audit_logs for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_accounts on public.ledger_accounts for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_journals on public.ledger_journals for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_lines on public.ledger_lines for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_statements on public.statements for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_payouts on public.payouts for select to authenticated using(public.current_app_role()='owner');

grant select on public.cities,public.stores,public.categories,public.products to anon,authenticated;
grant select on public.profiles,public.addresses,public.orders,public.order_items,public.order_events,
  public.courier_profiles,public.notifications,public.loyalty_ledger to authenticated;
grant insert on public.addresses,public.orders,public.order_events to authenticated;
grant update (display_name,preferred_language) on public.profiles to authenticated;

-- Owner policies for the remaining operational, finance and support tables.
do $$
declare t text;
begin
  foreach t in array array[
    'store_hours','store_payment_profiles','incidents','admin_alerts','courier_device_requests','categories','products','option_groups','options','courier_profiles','courier_devices','courier_locations','offers','ratings','receipts','fraud_events',
    'statement_payments','deposits','refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events','complaints',
    'promos','ad_campaigns','badges','push_subscriptions','jobs','files','ledger_accounts','ledger_journals','ledger_lines','statements','payouts'
  ] loop
    execute format('create policy owner_all on public.%I for all to authenticated using (public.current_app_role() = ''owner'') with check (public.current_app_role() = ''owner'')', t);
  end loop;
end; $$;

-- Explicit table grants are required on new Supabase projects with Data API auto-exposure disabled.
grant select,insert,update,delete on all tables in schema public to authenticated;
grant usage,select on all sequences in schema public to authenticated;
grant select on public.cities,public.stores,public.categories,public.products to anon;

-- All order writes must pass through private, validated transactional functions.
revoke insert,update,delete on public.orders,public.order_items,public.order_events from authenticated;
revoke insert on public.receipts from authenticated;
 
),
  status text not null default 'pending' check(status in ('pending','approved','rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  unique(courier_user_id,device_fingerprint_hash)
);
create index courier_device_requests_pending_idx on public.courier_device_requests(status,requested_at);

create table public.courier_locations (
  id bigint generated always as identity primary key,
  courier_user_id uuid not null references public.courier_profiles(user_id) on delete cascade,
  latitude double precision not null,
  longitude double precision not null,
  accuracy_m double precision,
  recorded_at timestamptz not null default now()
);
create index courier_locations_recent_idx on public.courier_locations(courier_user_id,recorded_at desc);

create or replace function public.touch_courier_location_profile()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $mishwar$
begin
  update public.courier_profiles set last_location_at=new.recorded_at where user_id=new.courier_user_id;
  return new;
end;
$mishwar$;
revoke all on function public.touch_courier_location_profile() from public,anon,authenticated;
create trigger courier_location_updates_profile after insert on public.courier_locations
for each row execute function public.touch_courier_location_profile();

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number bigint generated always as identity unique,
  customer_user_id uuid not null references public.profiles(id),
  store_id uuid references public.stores(id),
  courier_user_id uuid references public.courier_profiles(user_id),
  city_id uuid not null references public.cities(id),
  address_id uuid references public.addresses(id),
  delivery_address_snapshot jsonb not null default '{}'::jsonb,
  store_name_snapshot text not null default '',
  order_type text not null default 'store' check (order_type in ('store','errand','family')),
  status public.order_status not null default 'PLACED',
  payment_status public.payment_status not null default 'pending',
  payment_details_snapshot jsonb not null default '{}'::jsonb,
  currency text not null default 'SDG' check(currency='SDG'),
  items_subtotal_sdg bigint not null default 0 check(items_subtotal_sdg >= 0),
  delivery_fee_sdg bigint not null default 0 check(delivery_fee_sdg >= 0),
  tip_sdg bigint not null default 0 check(tip_sdg >= 0),
  abroad_fee_sdg bigint not null default 0 check(abroad_fee_sdg >= 0),
  total_sdg bigint not null default 0 check(total_sdg >= 0),
  courier_percent integer not null default 40 check(courier_percent between 0 and 100),
  courier_share_sdg bigint not null default 0 check(courier_share_sdg >= 0),
  platform_share_sdg bigint not null default 0 check(platform_share_sdg >= 0),
  expected_delivery_at timestamptz,
  needs_review boolean not null default false,
  handover_code_hash text,
  handover_verified_at timestamptz,
  handover_attempts integer not null default 0 check(handover_attempts between 0 and 20),
  tracking_token_hash text unique,
  recipient_name text,
  recipient_phone text,
  gift_note text,
  pickup_latitude double precision,
  pickup_longitude double precision,
  dropoff_latitude double precision,
  dropoff_longitude double precision,
  distance_km numeric(6,1),
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(customer_user_id,idempotency_key),
  check(courier_share_sdg + platform_share_sdg = delivery_fee_sdg)
);
create index orders_customer_created_idx on public.orders(customer_user_id,created_at desc);
create index orders_store_status_idx on public.orders(store_id,status,created_at);
create index orders_courier_status_idx on public.orders(courier_user_id,status,created_at);
create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id),
  product_name_snapshot text not null,
  quantity integer not null check(quantity between 1 and 100),
  unit_price_sdg bigint not null check(unit_price_sdg >= 0),
  options_snapshot jsonb not null default '[]'::jsonb,
  line_total_sdg bigint not null check(line_total_sdg >= 0)
);
create table public.order_events (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id) on delete cascade,
  from_status public.order_status,
  to_status public.order_status not null,
  actor_user_id uuid references public.profiles(id),
  reason text,
  created_at timestamptz not null default now()
);
create index order_events_order_idx on public.order_events(order_id,id);

create table public.offers (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  courier_user_id uuid not null references public.courier_profiles(user_id),
  status text not null default 'offered' check(status in ('offered','accepted','declined','expired','cancelled')),
  expires_at timestamptz not null,
  responded_at timestamptz,
  created_at timestamptz not null default now()
);
create index offers_courier_pending_idx on public.offers(courier_user_id,status,expires_at);
create unique index offers_order_courier_unique on public.offers(order_id,courier_user_id);
create table public.ratings (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  author_user_id uuid not null references public.profiles(id),
  target_user_id uuid references public.profiles(id),
  store_id uuid references public.stores(id),
  score smallint not null check(score between 1 and 5),
  comment text,
  created_at timestamptz not null default now()
);
create table public.receipts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id),
  private_path text not null,
  sha256_hash text not null,
  perceptual_hash text,
  transaction_reference text not null unique,
  amount_sdg bigint not null check(amount_sdg > 0),
  verification_status text not null default 'pending' check(verification_status in ('pending','verified','rejected')),
  created_at timestamptz not null default now(),
  unique(sha256_hash)
);
create table public.fraud_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id),
  event_type text not null,
  severity text not null default 'warning' check(severity in ('info','warning','critical')),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.ledger_accounts (
  code text primary key,
  name_ar text not null,
  normal_balance text not null check(normal_balance in ('debit','credit'))
);
create table public.ledger_journals (
  id uuid primary key default gen_random_uuid(),
  event_type text not null,
  reference_id text not null,
  description text not null,
  posted_at timestamptz not null default now(),
  created_by uuid references public.profiles(id),
  unique(event_type,reference_id)
);
create table public.ledger_lines (
  id bigint generated always as identity primary key,
  journal_id uuid not null references public.ledger_journals(id) on delete restrict,
  account_code text not null references public.ledger_accounts(code),
  debit_sdg bigint not null default 0 check(debit_sdg >= 0),
  credit_sdg bigint not null default 0 check(credit_sdg >= 0),
  check ((debit_sdg = 0) <> (credit_sdg = 0))
);
create index ledger_lines_journal_idx on public.ledger_lines(journal_id);
create table public.statements (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  period_start date not null,
  period_end date not null,
  amount_due_sdg bigint not null check(amount_due_sdg >= 0),
  status text not null default 'unpaid' check(status in ('unpaid','pending_review','paid','rejected','overdue')),
  due_at timestamptz,
  created_at timestamptz not null default now(),
  unique(store_id,period_start,period_end)
);
create table public.statement_payments (
  id uuid primary key default gen_random_uuid(),
  statement_id uuid not null references public.statements(id),
  receipt_path text not null,
  reference text not null,
  amount_sdg bigint not null check(amount_sdg > 0),
  status text not null default 'pending' check(status in ('pending','received','rejected')),
  created_at timestamptz not null default now()
);
create table public.payouts (
  id uuid primary key default gen_random_uuid(),
  courier_user_id uuid not null references public.courier_profiles(user_id),
  amount_sdg bigint not null check(amount_sdg >= 0),
  period_start timestamptz not null,
  period_end timestamptz not null,
  status text not null default 'pending' check(status in ('pending','sent','disputed','cancelled')),
  transfer_reference text,
  sent_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.deposits (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  amount_sdg bigint not null check(amount_sdg >= 0),
  balance_sdg bigint not null check(balance_sdg between 0 and amount_sdg),
  created_at timestamptz not null default now()
);
create table public.refunds (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  amount_sdg bigint not null check(amount_sdg > 0),
  reason text not null,
  status text not null default 'pending' check(status in ('pending','approved','paid','rejected')),
  proof_path text,
  created_at timestamptz not null default now()
);
create table public.reconciliations (
  id uuid primary key default gen_random_uuid(),
  uploaded_by uuid not null references public.profiles(id),
  source_file_path text not null,
  total_rows integer not null default 0,
  matched_rows integer not null default 0,
  unmatched_rows integer not null default 0,
  status text not null default 'pending' check(status in ('pending','completed','failed')),
  created_at timestamptz not null default now()
);

create table public.chat_threads (
  id uuid primary key default gen_random_uuid(),
  customer_user_id uuid references public.profiles(id),
  assigned_staff_user_id uuid references public.profiles(id),
  department text not null check(department in ('reception','disputes','finance','stores','couriers','marketing')),
  city_id uuid references public.cities(id),
  status text not null default 'open' check(status in ('open','waiting_human','closed')),
  created_at timestamptz not null default now()
);
create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.chat_threads(id) on delete cascade,
  sender_user_id uuid references public.profiles(id),
  sender_kind text not null check(sender_kind in ('customer','staff','owner','ai','system')),
  body text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid references public.chat_threads(id),
  order_id uuid references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  status text not null default 'open' check(status in ('open','assigned','resolved','closed')),
  created_at timestamptz not null default now()
);
create table public.incidents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  order_id uuid references public.orders(id),
  reason text not null,
  latitude double precision,
  longitude double precision,
  status text not null default 'open' check(status in ('open','acknowledged','resolved')),
  created_at timestamptz not null default now(),
  check(latitude is null or latitude between -90 and 90),
  check(longitude is null or longitude between -180 and 180)
);
create index incidents_open_idx on public.incidents(status,created_at desc);
create table public.admin_alerts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  alert_type text not null,
  message text not null,
  status text not null default 'open' check(status in ('open','acknowledged','resolved')),
  created_at timestamptz not null default now(),
  unique(order_id,alert_type)
);
create index admin_alerts_open_idx on public.admin_alerts(status,created_at desc);
create table public.disputes (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  status text not null default 'open' check(status in ('open','investigating','proposed','resolved','rejected')),
  resolution text,
  created_at timestamptz not null default now()
);
create table public.dispute_events (
  id bigint generated always as identity primary key,
  dispute_id uuid not null references public.disputes(id) on delete cascade,
  actor_user_id uuid references public.profiles(id),
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.complaints (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  details text not null,
  status text not null default 'open',
  created_at timestamptz not null default now()
);
create table public.promos (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  discount_type text not null check(discount_type in ('fixed','percent','free_delivery')),
  value integer not null default 0 check(value >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  max_uses integer,
  uses_count integer not null default 0,
  is_active boolean not null default true
);
create table public.ad_campaigns (
  id uuid primary key default gen_random_uuid(),
  store_id uuid references public.stores(id),
  title text not null,
  placement text not null check(placement in ('home_banner','category_top')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  budget_sdg bigint not null check(budget_sdg >= 0),
  status text not null default 'pending'
);
create table public.badges (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  badge_type text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  is_active boolean not null default true
);
create table public.loyalty_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id),
  order_id uuid references public.orders(id),
  points_delta integer not null,
  reason text not null,
  created_at timestamptz not null default now()
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text not null unique,
  subscription jsonb not null,
  created_at timestamptz not null default now()
);
create table public.settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);
create table public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id),
  action text not null,
  target_type text not null,
  target_id text,
  before_data jsonb,
  after_data jsonb,
  ip_address inet,
  created_at timestamptz not null default now()
);
create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  job_type text not null,
  payload jsonb not null default '{}'::jsonb,
  run_at timestamptz not null,
  attempts integer not null default 0,
  status text not null default 'pending' check(status in ('pending','running','done','failed')),
  created_at timestamptz not null default now()
);
create table public.files (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references public.profiles(id),
  bucket text not null,
  object_path text not null unique,
  mime_type text not null,
  size_bytes bigint not null check(size_bytes > 0),
  purpose text not null check(purpose in ('receipt','identity','licence','prescription','delivery_proof','other')),
  is_private boolean not null default true,
  created_at timestamptz not null default now()
);

-- Deferred integrity constraint: a journal cannot commit unless it has at least two balanced lines.
create or replace function public.check_ledger_journal_balance() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_journal uuid;
  v_count integer;
  v_debits numeric;
  v_credits numeric;
begin
  if tg_table_name='ledger_journals' then v_journal := new.id;
  else v_journal := new.journal_id; end if;
  select count(*),coalesce(sum(debit_sdg),0),coalesce(sum(credit_sdg),0)
    into v_count,v_debits,v_credits
    from public.ledger_lines where journal_id=v_journal;
  if v_count < 2 or v_debits <> v_credits then
    raise exception 'LEDGER_JOURNAL_UNBALANCED';
  end if;
  return null;
end;
$$;
create constraint trigger ledger_journal_must_balance
after insert on public.ledger_journals
deferrable initially deferred for each row execute function public.check_ledger_journal_balance();
create constraint trigger ledger_lines_must_balance
after insert on public.ledger_lines
deferrable initially deferred for each row execute function public.check_ledger_journal_balance();

-- Timestamp maintenance.
create or replace function public.set_updated_at() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin new.updated_at = now(); return new; end; $$;
create trigger profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();
create trigger stores_updated_at before update on public.stores for each row execute function public.set_updated_at();
create trigger orders_updated_at before update on public.orders for each row execute function public.set_updated_at();

-- Append-only records cannot be edited or deleted by ordinary application paths.
create or replace function public.reject_immutable_mutation() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin raise exception 'IMMUTABLE_RECORD'; end; $$;
create trigger order_events_immutable before update or delete on public.order_events for each row execute function public.reject_immutable_mutation();
create trigger audit_logs_immutable before update or delete on public.audit_logs for each row execute function public.reject_immutable_mutation();
create trigger ledger_journals_immutable before update or delete on public.ledger_journals for each row execute function public.reject_immutable_mutation();
create trigger ledger_lines_immutable before update or delete on public.ledger_lines for each row execute function public.reject_immutable_mutation();

-- Only JWT app_metadata is trusted for privileged roles; user_metadata is deliberately never consulted.
create or replace function public.current_app_role() returns text
language sql stable security invoker
set search_path=pg_catalog,auth,public,pg_temp
as $fn$
  select case
    when coalesce(auth.jwt()->'app_metadata'->>'role','customer')='owner'
      and coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then 'owner_unverified'
    else coalesce(auth.jwt()->'app_metadata'->>'role','customer')
  end;
$fn$;

create or replace function public.guard_store_payment_profile() returns trigger
language plpgsql set search_path = public, pg_temp as $fn$
declare v_bank_fields_changed boolean := false;
begin
  if tg_op='INSERT' then
    if new.is_verified and current_user not in ('postgres','supabase_admin')
       and public.current_app_role()<>'owner'
       and coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then
      raise exception 'PAYMENT_PROFILE_REQUIRES_OWNER_VERIFICATION';
    end if;
  else
    v_bank_fields_changed := (new.bank_name,new.account_name,new.account_number,new.transfer_instructions)
       is distinct from (old.bank_name,old.account_name,old.account_number,old.transfer_instructions);
    if v_bank_fields_changed then
      new.is_verified := false;
      new.verified_at := null;
    end if;
    if new.is_verified is distinct from old.is_verified and not v_bank_fields_changed
       and current_user not in ('postgres','supabase_admin')
       and public.current_app_role()<>'owner'
       and coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then
      raise exception 'PAYMENT_PROFILE_VERIFICATION_FORBIDDEN';
    end if;
  end if;
  new.updated_at := now();
  return new;
end; $fn$;
create trigger store_payment_profile_guard before insert or update on public.store_payment_profiles
for each row execute function public.guard_store_payment_profile();

-- Profile bootstrap: role is always customer. User metadata is used only for a display name.
create or replace function public.handle_new_auth_user() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles(id,role,status,display_name,phone_e164)
  values (
    new.id,
    'customer',
    case when new.email_confirmed_at is not null or new.phone_confirmed_at is not null then 'active'::public.account_status else 'pending'::public.account_status end,
    coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''), nullif(new.email,''), nullif(new.phone,''), 'مستخدم'),
    nullif(new.phone,'')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_auth_user() from public, anon, authenticated;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.sync_auth_verification_status() returns trigger
language plpgsql security definer
set search_path=public,pg_temp
as $mishwar$
begin
  if new.email_confirmed_at is not null or new.phone_confirmed_at is not null then
    update public.profiles set status='active'
    where id=new.id and role='customer' and status='pending';
  end if;
  return new;
end;
$mishwar$;
revoke all on function public.sync_auth_verification_status() from public,anon,authenticated;
drop trigger if exists on_auth_user_verified on auth.users;
create trigger on_auth_user_verified after update of email_confirmed_at,phone_confirmed_at on auth.users
for each row execute function public.sync_auth_verification_status();

create or replace function public.prevent_profile_role_change() returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.role <> old.role and current_user not in ('postgres','supabase_admin')
     and public.current_app_role() <> 'owner'
     and coalesce(current_setting('request.jwt.claim.role', true),'') <> 'service_role' then
    raise exception 'ROLE_CHANGE_FORBIDDEN';
  end if;
  return new;
end;
$$;
create trigger profiles_role_guard before update on public.profiles
for each row execute function public.prevent_profile_role_change();

-- Atomic optimistic-lock state transition. The private SECURITY DEFINER function
-- is narrowly scoped, validates the caller and never accepts a client-supplied actor id.
create or replace function private.post_order_delivery_ledger(p_order_id uuid)
returns uuid
language plpgsql security definer
set search_path=pg_catalog,public,private,pg_temp
as $mishwar$
declare
  v_order public.orders;
  v_journal uuid;
  v_receivable bigint;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'DELIVERED' then raise exception 'ORDER_NOT_DELIVERED'; end if;
  select id into v_journal from public.ledger_journals where event_type='ORDER_DELIVERED' and reference_id=p_order_id::text;
  if found then return v_journal; end if;
  v_receivable:=v_order.delivery_fee_sdg+v_order.tip_sdg;
  if v_receivable<=0 then return null; end if;
  insert into public.ledger_journals(event_type,reference_id,description,created_by)
  values('ORDER_DELIVERED',p_order_id::text,'تسوية حصة التوصيل ومستحقات المندوب للطلب '||v_order.order_number,v_order.courier_user_id)
  returning id into v_journal;
  insert into public.ledger_lines(journal_id,account_code,debit_sdg,credit_sdg)
  values
    (v_journal,'STORE_RECEIVABLE',v_receivable,0),
    (v_journal,'PLATFORM_DELIVERY_SHARE',0,v_order.platform_share_sdg),
    (v_journal,'COURIER_PAYABLE',0,v_order.courier_share_sdg+v_order.tip_sdg);
  return v_journal;
end;
$mishwar$;
revoke all on function private.post_order_delivery_ledger(uuid) from public,anon,authenticated;

create or replace function private.require_owner_mfa()
returns void
language plpgsql stable
set search_path=pg_catalog,auth,private,pg_temp
as $mishwar$
begin
  if coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then raise exception 'OWNER_MFA_REQUIRED'; end if;
end;
$mishwar$;
revoke all on function private.require_owner_mfa() from public,anon,authenticated;

create or replace function private.transition_order(
  p_order_id uuid,
  p_expected_status public.order_status,
  p_next_status public.order_status,
  p_reason text default null
) returns public.orders
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_order public.orders;
  v_actor uuid := auth.uid();
  v_role text := coalesce(auth.jwt() -> 'app_metadata' ->> 'role','customer');
  v_store_owner boolean := false;
  v_staff_allowed boolean := false;
  v_allowed boolean := false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status <> p_expected_status then raise exception 'ORDER_STATE_CONFLICT'; end if;

  select exists(select 1 from public.stores s where s.id=v_order.store_id and s.owner_user_id=v_actor)
    into v_store_owner;
  select exists(
    select 1 from public.staff_permissions p
    where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
      and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id))
  ) into v_staff_allowed;

  v_allowed := case
    when v_role='owner' or (v_role='staff' and v_staff_allowed) then
      case p_expected_status
        when 'PLACED' then p_next_status in ('ACCEPTED','REJECTED','CANCELLED','EXPIRED')
        when 'ACCEPTED' then p_next_status in ('PREPARING','CANCELLED')
        when 'PREPARING' then p_next_status in ('READY','CANCELLED')
        when 'READY' then p_next_status in ('ASSIGNED','CANCELLED')
        when 'ASSIGNED' then p_next_status in ('PICKED_UP','CANCELLED')
        when 'PICKED_UP' then p_next_status='ON_THE_WAY'
        when 'ON_THE_WAY' then p_next_status='DELIVERED'
        else false end
    when v_store_owner then
      (p_expected_status='PLACED' and p_next_status in ('ACCEPTED','REJECTED'))
      or (p_expected_status='ACCEPTED' and p_next_status='PREPARING')
      or (p_expected_status='PREPARING' and p_next_status='READY')
    when v_order.courier_user_id=v_actor then
      (p_expected_status='ASSIGNED' and p_next_status='PICKED_UP')
      or (p_expected_status='PICKED_UP' and p_next_status='ON_THE_WAY')
      or (p_expected_status='ON_THE_WAY' and p_next_status='DELIVERED' and v_order.handover_verified_at is not null)
    when v_order.customer_user_id=v_actor then
      (p_expected_status='PLACED' and p_next_status='CANCELLED')
    else false end;

  if not v_allowed then raise exception 'ORDER_TRANSITION_FORBIDDEN'; end if;
  if p_expected_status='PLACED' and p_next_status='ACCEPTED' and v_order.payment_status <> 'verified'
  then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
  if p_next_status='DELIVERED' and v_order.handover_verified_at is null
  then raise exception 'HANDOVER_QR_REQUIRED'; end if;

  update public.orders set status=p_next_status
   where id=p_order_id and status=p_expected_status returning * into v_order;
  if not found then raise exception 'ORDER_STATE_CONFLICT'; end if;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
   values(p_order_id,p_expected_status,p_next_status,v_actor,p_reason);
  if p_next_status='DELIVERED' then perform private.post_order_delivery_ledger(p_order_id); end if;
  return v_order;
end;
$$;
revoke all on function private.transition_order(uuid,public.order_status,public.order_status,text) from public, anon;
grant execute on function private.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

-- Verify the one-time handover code. Five invalid attempts mark the order for review.
create or replace function private.verify_order_handover(p_order_id uuid,p_code text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_order public.orders;
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_code is null or p_code !~ '^[0-9]{4}$' then raise exception 'INVALID_HANDOVER_CODE'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.courier_user_id is distinct from v_actor or v_order.status <> 'ON_THE_WAY'
  then raise exception 'HANDOVER_FORBIDDEN'; end if;
  if v_order.handover_verified_at is not null then return true; end if;
  if v_order.handover_attempts >= 5 then raise exception 'HANDOVER_LOCKED'; end if;
  if v_order.handover_code_hash is null or v_order.handover_code_hash <> encode(digest(p_code,'sha256'),'hex') then
    update public.orders set handover_attempts=handover_attempts+1,
      needs_review=(handover_attempts+1 >= 5) where id=p_order_id;
    return false;
  end if;
  update public.orders set handover_verified_at=now() where id=p_order_id;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
    values(p_order_id,'ON_THE_WAY','ON_THE_WAY',v_actor,'QR/OTP handover verified');
  return true;
end;
$$;
revoke all on function private.verify_order_handover(uuid,text) from public, anon;
grant execute on function private.verify_order_handover(uuid,text) to authenticated;

-- Server-side store checkout. Prices and delivery shares are recalculated from trusted database rows.
create or replace function private.create_store_order(
  p_store_id uuid,
  p_address_id uuid,
  p_items jsonb,
  p_tip_sdg bigint,
  p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_store public.stores;
  v_payment public.store_payment_profiles;
  v_address public.addresses;
  v_city public.cities;
  v_item record;
  v_price bigint;
  v_name text;
  v_subtotal bigint := 0;
  v_minimum bigint := 0;
  v_straight_km double precision;
  v_distance_km numeric(6,1);
  v_fee bigint;
  v_courier_percent integer;
  v_courier_share bigint;
  v_platform_share bigint;
  v_total bigint;
  v_code_bytes bytea;
  v_code_int integer;
  v_code text;
  v_order public.orders;
  v_existing public.orders;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.role='customer' and p.status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_tip_sdg is null or p_tip_sdg < 0 or p_tip_sdg > 100000000 then raise exception 'INVALID_TIP'; end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) < 8 or length(p_idempotency_key) > 120 then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'INVALID_ORDER_ITEMS';
  end if;

  select * into v_existing from public.orders
    where customer_user_id=v_actor and idempotency_key=p_idempotency_key for update;
  if found then
    v_code := null;
    if v_existing.status not in ('DELIVERED','REJECTED','CANCELLED','EXPIRED')
       and v_existing.handover_verified_at is null then
      v_code_bytes := gen_random_bytes(4);
      v_code_int := 1000 + mod(
        get_byte(v_code_bytes,0)::bigint*16777216 +
        get_byte(v_code_bytes,1)::bigint*65536 +
        get_byte(v_code_bytes,2)::bigint*256 +
        get_byte(v_code_bytes,3)::bigint, 9000
      )::integer;
      v_code := lpad(v_code_int::text,4,'0');
      update public.orders set handover_code_hash=encode(digest(v_code,'sha256'),'hex'),handover_attempts=0
       where id=v_existing.id;
    end if;
    return jsonb_build_object(
      'order_id',v_existing.id,'order_number',v_existing.order_number,'replayed',true,
      'handover_code',v_code,'items_subtotal_sdg',v_existing.items_subtotal_sdg,
      'delivery_fee_sdg',v_existing.delivery_fee_sdg,'tip_sdg',v_existing.tip_sdg,
      'total_sdg',v_existing.total_sdg,'courier_percent',v_existing.courier_percent,
      'courier_share_sdg',v_existing.courier_share_sdg,'platform_share_sdg',v_existing.platform_share_sdg
    );
  end if;

  select * into v_store from public.stores
    where id=p_store_id and status='approved' and is_open=true and is_demo=false for share;
  if not found then raise exception 'STORE_NOT_AVAILABLE'; end if;
  select * into v_payment from public.store_payment_profiles where store_id=v_store.id and is_verified=true;
  if not found or coalesce(trim(v_payment.bank_name),'')='' or coalesce(trim(v_payment.account_number),'')='' then
    raise exception 'STORE_PAYMENT_DETAILS_MISSING';
  end if;
  select * into v_address from public.addresses where id=p_address_id and user_id=v_actor;
  if not found then raise exception 'ADDRESS_NOT_FOUND'; end if;
  select * into v_city from public.cities where id=v_store.city_id and is_active=true;
  if not found then raise exception 'CITY_NOT_AVAILABLE'; end if;
  if v_store.latitude is null or v_store.longitude is null then raise exception 'STORE_LOCATION_UNAVAILABLE'; end if;

  for v_item in
    select * from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  loop
    if v_item.product_id is null or v_item.quantity is null or v_item.quantity < 1 or v_item.quantity > 100 then
      raise exception 'INVALID_ORDER_ITEM';
    end if;
    select p.price_sdg,p.name_ar into v_price,v_name
      from public.products p
      where p.id=v_item.product_id and p.store_id=p_store_id and p.is_available=true and p.is_demo=false;
    if not found then raise exception 'PRODUCT_NOT_AVAILABLE'; end if;
    v_subtotal := v_subtotal + v_price * v_item.quantity;
  end loop;

  v_minimum := greatest(v_store.minimum_order_sdg,v_city.minimum_order_sdg);
  if v_subtotal < v_minimum then raise exception 'MINIMUM_ORDER_NOT_MET'; end if;

  v_straight_km := 6371.0 * acos(least(1.0,greatest(-1.0,
    sin(radians(v_store.latitude))*sin(radians(v_address.latitude)) +
    cos(radians(v_store.latitude))*cos(radians(v_address.latitude)) *
    cos(radians(v_store.longitude-v_address.longitude))
  )));
  v_distance_km := round((v_straight_km * 1.3)::numeric,1);
  if v_distance_km > 25 then raise exception 'MAX_DELIVERY_DISTANCE_EXCEEDED'; end if;

  if v_distance_km <= 3 then v_fee:=10000;
  elsif v_distance_km <= 5 then v_fee:=15000;
  elsif v_distance_km <= 8 then v_fee:=22000;
  elsif v_distance_km <= 12 then v_fee:=27000;
  elsif v_distance_km <= 15 then v_fee:=32000;
  else v_fee:=32000 + ceil(v_distance_km-15)::bigint*3000;
  end if;
  if v_distance_km <= 5 then v_courier_percent:=40;
  elsif v_distance_km <= 12 then v_courier_percent:=50;
  else v_courier_percent:=60;
  end if;
  v_courier_share := (v_fee * v_courier_percent) / 100;
  v_platform_share := v_fee - v_courier_share;
  v_total := v_subtotal + v_fee + p_tip_sdg;

  v_code_bytes := gen_random_bytes(4);
  v_code_int := 1000 + mod(
    get_byte(v_code_bytes,0)::bigint*16777216 +
    get_byte(v_code_bytes,1)::bigint*65536 +
    get_byte(v_code_bytes,2)::bigint*256 +
    get_byte(v_code_bytes,3)::bigint, 9000
  )::integer;
  v_code := lpad(v_code_int::text,4,'0');

  insert into public.orders(
    customer_user_id,store_id,city_id,address_id,delivery_address_snapshot,store_name_snapshot,order_type,status,payment_status,payment_details_snapshot,
    items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,courier_percent,
    courier_share_sdg,platform_share_sdg,distance_km,handover_code_hash,idempotency_key
  ) values (
    v_actor,v_store.id,v_store.city_id,v_address.id,
    jsonb_build_object('label',v_address.label,'address_text',v_address.address_text,'building',v_address.building,'floor',v_address.floor,'notes',v_address.notes,'latitude',v_address.latitude,'longitude',v_address.longitude),
    v_store.name,'store','PLACED','pending',jsonb_build_object('bank_name',v_payment.bank_name,'account_name',v_payment.account_name,'account_number',v_payment.account_number,'instructions',v_payment.transfer_instructions),
    v_subtotal,v_fee,p_tip_sdg,v_total,v_courier_percent,
    v_courier_share,v_platform_share,v_distance_km,encode(digest(v_code,'sha256'),'hex'),p_idempotency_key
  ) returning * into v_order;

  for v_item in
    select * from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  loop
    select p.price_sdg,p.name_ar into v_price,v_name
      from public.products p
      where p.id=v_item.product_id and p.store_id=p_store_id and p.is_available=true and p.is_demo=false;
    insert into public.order_items(order_id,product_id,product_name_snapshot,quantity,unit_price_sdg,line_total_sdg)
    values(v_order.id,v_item.product_id,v_name,v_item.quantity,v_price,v_price*v_item.quantity);
  end loop;

  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,null,'PLACED',v_actor,'Customer checkout');
  return jsonb_build_object(
    'order_id',v_order.id,'order_number',v_order.order_number,'replayed',false,
    'handover_code',v_code,'distance_km',v_distance_km,'items_subtotal_sdg',v_subtotal,
    'delivery_fee_sdg',v_fee,'tip_sdg',p_tip_sdg,'total_sdg',v_total,
    'courier_percent',v_courier_percent,'courier_share_sdg',v_courier_share,
    'platform_share_sdg',v_platform_share,'payment_status','pending',
    'payment_details',jsonb_build_object('bank_name',v_payment.bank_name,'account_name',v_payment.account_name,'account_number',v_payment.account_number,'instructions',v_payment.transfer_instructions)
  );
end;
$$;
revoke all on function private.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function private.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

-- Receipt registration and merchant payment verification are atomic and audited.
create or replace function private.register_receipt(
  p_order_id uuid,p_private_path text,p_sha256_hash text,p_transaction_reference text,p_amount_sdg bigint
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,storage,pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
  v_order public.orders;
  v_receipt_id uuid;
  v_strikes integer;
  v_blocked boolean := false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_private_path is null or p_private_path not like v_actor::text||'/'||p_order_id::text||'/%' then raise exception 'INVALID_RECEIPT_PATH'; end if;
  if p_sha256_hash is null or length(p_sha256_hash)<>64 or lower(p_sha256_hash) ~ '[^0-9a-f]' then raise exception 'INVALID_RECEIPT_HASH'; end if;
  if p_transaction_reference is null or length(trim(p_transaction_reference)) not between 3 and 120 then raise exception 'INVALID_TRANSACTION_REFERENCE'; end if;
  if p_amount_sdg is null or p_amount_sdg<=0 then raise exception 'INVALID_RECEIPT_AMOUNT'; end if;
  if not exists(select 1 from storage.objects o where o.bucket_id='mishwar-private' and o.name=p_private_path) then raise exception 'RECEIPT_FILE_NOT_FOUND'; end if;

  select * into v_order from public.orders where id=p_order_id and customer_user_id=v_actor for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status<>'PLACED' or v_order.payment_status not in ('pending','rejected') then raise exception 'ORDER_NOT_AWAITING_PAYMENT'; end if;
  if p_amount_sdg<>v_order.total_sdg then raise exception 'RECEIPT_AMOUNT_MISMATCH'; end if;

  begin
    insert into public.receipts(order_id,uploaded_by,private_path,sha256_hash,transaction_reference,amount_sdg)
    values(p_order_id,v_actor,p_private_path,lower(p_sha256_hash),trim(p_transaction_reference),p_amount_sdg)
    returning id into v_receipt_id;
  exception when unique_violation then
    insert into public.fraud_events(user_id,event_type,severity,details)
    values(v_actor,'DUPLICATE_RECEIPT','critical',jsonb_build_object('order_id',p_order_id,'transaction_reference',p_transaction_reference,'sha256_hash',lower(p_sha256_hash)));
    select count(*) into v_strikes from public.fraud_events
      where user_id=v_actor and event_type='DUPLICATE_RECEIPT' and created_at>now()-interval '30 days';
    if v_strikes>=3 then update public.profiles set status='blocked' where id=v_actor; v_blocked:=true; end if;
    insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
    values(v_actor,'DUPLICATE_RECEIPT_REJECTED','order',p_order_id::text,jsonb_build_object('strikes',v_strikes,'blocked',v_blocked));
    return jsonb_build_object('accepted',false,'reason','DUPLICATE_RECEIPT','strikes',v_strikes,'blocked',v_blocked);
  end;

  if v_order.payment_status='rejected' then update public.orders set payment_status='pending' where id=p_order_id; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'RECEIPT_UPLOADED','order',p_order_id::text,jsonb_build_object('receipt_id',v_receipt_id,'amount_sdg',p_amount_sdg));
  return jsonb_build_object('accepted',true,'receipt_id',v_receipt_id,'verification_status','pending');
end;
$mishwar$;

create or replace function private.verify_order_payment(
  p_order_id uuid,p_receipt_id uuid,p_decision text,p_reason text default null
) returns public.orders
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_receipt public.receipts;
  v_store_owner boolean:=false;
  v_staff_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_decision not in ('verified','rejected') then raise exception 'INVALID_PAYMENT_DECISION'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  select exists(select 1 from public.stores s where s.id=v_order.store_id and s.owner_user_id=v_actor) into v_store_owner;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area in ('finance','orders') and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id))) into v_staff_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not v_store_owner and not (v_role='staff' and v_staff_allowed) then raise exception 'PAYMENT_VERIFICATION_FORBIDDEN'; end if;
  if v_order.status<>'PLACED' or v_order.payment_status not in ('pending','rejected') then raise exception 'ORDER_NOT_AWAITING_PAYMENT'; end if;
  select * into v_receipt from public.receipts where id=p_receipt_id and order_id=p_order_id and verification_status='pending' for update;
  if not found then raise exception 'RECEIPT_NOT_FOUND'; end if;

  update public.receipts set verification_status=p_decision where id=p_receipt_id;
  update public.orders set payment_status=p_decision::public.payment_status where id=p_order_id returning * into v_order;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(p_order_id,v_order.status,v_order.status,v_actor,'Payment '||p_decision||coalesce(': '||left(p_reason,300),''));
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,before_data,after_data)
  values(v_actor,'PAYMENT_'||upper(p_decision),'order',p_order_id::text,
    jsonb_build_object('payment_status',v_receipt.verification_status),
    jsonb_build_object('payment_status',p_decision,'receipt_id',p_receipt_id,'reason',left(p_reason,300)));
  return v_order;
end;
$mishwar$;

create or replace function private.verify_store_payment_profile(p_store_id uuid)
returns boolean
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or coalesce(auth.jwt()->'app_metadata'->>'role','')<>'owner'
     or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='owner' and p.status='active') then raise exception 'OWNER_REQUIRED'; end if;
  perform private.require_owner_mfa();
  update public.store_payment_profiles set is_verified=true,verified_at=now() where store_id=p_store_id;
  if not found then raise exception 'PAYMENT_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'STORE_PAYMENT_PROFILE_VERIFIED','store',p_store_id::text,jsonb_build_object('verified',true));
  return true;
end;
$mishwar$;

revoke all on function private.register_receipt(uuid,text,text,text,bigint) from public,anon;
grant execute on function private.register_receipt(uuid,text,text,text,bigint) to authenticated;
revoke all on function private.verify_order_payment(uuid,uuid,text,text) from public,anon;
grant execute on function private.verify_order_payment(uuid,uuid,text,text) to authenticated;
revoke all on function private.verify_store_payment_profile(uuid) from public,anon;
grant execute on function private.verify_store_payment_profile(uuid) to authenticated;

create or replace function public.register_receipt(
 p_order_id uuid,p_private_path text,p_sha256_hash text,p_transaction_reference text,p_amount_sdg bigint
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.register_receipt(p_order_id,p_private_path,p_sha256_hash,p_transaction_reference,p_amount_sdg); $mishwar$;
revoke all on function public.register_receipt(uuid,text,text,text,bigint) from public,anon;
grant execute on function public.register_receipt(uuid,text,text,text,bigint) to authenticated;

create or replace function public.verify_order_payment(
 p_order_id uuid,p_receipt_id uuid,p_decision text,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_payment(p_order_id,p_receipt_id,p_decision,p_reason); $mishwar$;
revoke all on function public.verify_order_payment(uuid,uuid,text,text) from public,anon;
grant execute on function public.verify_order_payment(uuid,uuid,text,text) to authenticated;

create or replace function public.verify_store_payment_profile(p_store_id uuid)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_store_payment_profile(p_store_id); $mishwar$;
revoke all on function public.verify_store_payment_profile(uuid) from public,anon;
grant execute on function public.verify_store_payment_profile(uuid) to authenticated;

create or replace function private.set_courier_online(p_online boolean)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='courier' and p.status='active') then raise exception 'COURIER_NOT_ACTIVE'; end if;
  if p_online and not exists(select 1 from public.courier_profiles cp where cp.user_id=v_actor and cp.approval_status='approved' and cp.city_id is not null and cp.last_location_at>=now()-interval '3 minutes') then raise exception 'COURIER_LOCATION_REQUIRED'; end if;
  update public.courier_profiles set is_online=p_online where user_id=v_actor;
  if not found then raise exception 'COURIER_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,case when p_online then 'COURIER_ONLINE' else 'COURIER_OFFLINE' end,'courier',v_actor::text,jsonb_build_object('is_online',p_online));
  return p_online;
end;
$mishwar$;
revoke all on function private.set_courier_online(boolean) from public,anon;
grant execute on function private.set_courier_online(boolean) to authenticated;

create or replace function private.dispatch_next_courier(p_order_id uuid)
returns public.offers
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_order public.orders;
  v_offer public.offers;
  v_courier uuid;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then return null; end if;
  if exists(select 1 from public.offers f where f.order_id=p_order_id and f.status='offered' and f.expires_at>now()) then return null; end if;

  select cp.user_id into v_courier
  from public.courier_profiles cp
  join public.profiles p on p.id=cp.user_id and p.status='active' and p.role='courier'
  join public.stores st on st.id=v_order.store_id
  join lateral (
    select cl.latitude,cl.longitude,cl.recorded_at
    from public.courier_locations cl where cl.courier_user_id=cp.user_id
    order by cl.recorded_at desc limit 1
  ) loc on true
  where cp.city_id=v_order.city_id
    and cp.approval_status='approved'
    and cp.is_online=true
    and cp.last_location_at>=now()-interval '3 minutes'
    and loc.recorded_at>=now()-interval '3 minutes'
    and 6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    ))<=25
    and st.latitude is not null and st.longitude is not null
    and not exists(select 1 from public.orders active
      where active.courier_user_id=cp.user_id and active.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY'))
    and not exists(select 1 from public.offers previous
      where previous.order_id=p_order_id and previous.courier_user_id=cp.user_id)
  order by
    6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    )),
    (select count(*) from public.orders done where done.courier_user_id=cp.user_id and done.status='DELIVERED' and done.created_at>=now()-interval '7 days'),
    cp.created_at
  limit 1;

  if v_courier is null then
    if v_order.updated_at<=now()-interval '10 minutes' then
      insert into public.admin_alerts(order_id,alert_type,message)
      values(p_order_id,'NO_COURIER_ACCEPTED','لم يقبل أي مندوب الطلب خلال 10 دقائق؛ يلزم تدخل الإدارة.')
      on conflict(order_id,alert_type) do nothing;
    end if;
    return null;
  end if;

  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,v_courier,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'AUTO_DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',v_courier));
  return v_offer;
end;
$mishwar$;
revoke all on function private.dispatch_next_courier(uuid) from public,anon,authenticated;

create or replace function private.expire_dispatch_offers()
returns integer
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order uuid;
  v_count integer:=0;
  v_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role not in ('owner','courier') and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;

  for v_order in
    select distinct f.order_id from public.offers f join public.orders o on o.id=f.order_id where f.status='offered' and f.expires_at<=now()
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
  loop
    update public.offers set status='expired',responded_at=now()
    where order_id=v_order and status='offered' and expires_at<=now();
    v_count:=v_count+1;
    perform private.dispatch_next_courier(v_order);
  end loop;

  for v_order in
    select o.id from public.orders o
    where o.status='READY' and o.courier_user_id is null
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
      and not exists(select 1 from public.offers f where f.order_id=o.id and f.status='offered' and f.expires_at>now())
  loop
    perform private.dispatch_next_courier(v_order);
  end loop;
  return v_count;
end;
$mishwar$;
revoke all on function private.expire_dispatch_offers() from public,anon;
grant execute on function private.expire_dispatch_offers() to authenticated;

create or replace function private.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_offer public.offers;
  v_allowed boolean:=false;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=(select city_id from public.orders where id=p_order_id)))) into v_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_NOT_READY_FOR_DISPATCH'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=p_courier_user_id and p.role='courier' and p.status='active' and cp.approval_status='approved' and cp.is_online=true) then
    raise exception 'COURIER_NOT_AVAILABLE';
  end if;
  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,p_courier_user_id,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',p_courier_user_id));
  return v_offer;
end;
$mishwar$;
revoke all on function private.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function private.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function private.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_offer public.offers;
  v_order public.orders;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_decision not in ('accepted','declined') then raise exception 'INVALID_OFFER_DECISION'; end if;
  select * into v_offer from public.offers where id=p_offer_id and courier_user_id=v_actor for update;
  if not found then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status<>'offered' then raise exception 'OFFER_ALREADY_RESPONDED'; end if;
  if v_offer.expires_at<=now() then
    update public.offers set status='expired',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'reason','OFFER_EXPIRED');
  end if;
  if p_decision='declined' then
    update public.offers set status='declined',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'offer_id',p_offer_id);
  end if;
  select * into v_order from public.orders where id=v_offer.order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_ALREADY_ASSIGNED'; end if;
  update public.orders set courier_user_id=v_actor,status='ASSIGNED' where id=v_order.id returning * into v_order;
  update public.offers set status='accepted',responded_at=now() where id=p_offer_id;
  update public.offers set status='expired',responded_at=now() where order_id=v_order.id and id<>p_offer_id and status='offered';
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,'READY','ASSIGNED',v_actor,'Courier accepted dispatch offer');
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_ACCEPTED','order',v_order.id::text,jsonb_build_object('offer_id',p_offer_id));
  return jsonb_build_object('accepted',true,'order_id',v_order.id,'status',v_order.status);
end;
$mishwar$;
revoke all on function private.respond_to_offer(uuid,text) from public,anon;
grant execute on function private.respond_to_offer(uuid,text) to authenticated;

create or replace function private.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid(); v_incident uuid; v_active_order uuid;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_reason is null or length(trim(p_reason))<3 then raise exception 'INCIDENT_REASON_REQUIRED'; end if;
  if p_order_id is not null and not exists(select 1 from public.orders o where o.id=p_order_id and o.courier_user_id=v_actor and o.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY')) then raise exception 'INCIDENT_ORDER_NOT_ASSIGNED'; end if;
  if p_order_id is null then select id into v_active_order from public.orders where courier_user_id=v_actor and status in ('ASSIGNED','PICKED_UP','ON_THE_WAY') order by updated_at desc limit 1; end if;
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.incidents(user_id,order_id,reason,latitude,longitude)
  values(v_actor,coalesce(p_order_id,v_active_order),left(trim(p_reason),500),p_latitude,p_longitude) returning id into v_incident;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_EMERGENCY_REPORTED','incident',v_incident::text,jsonb_build_object('order_id',p_order_id));
  return v_incident;
end;
$mishwar$;
revoke all on function private.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function private.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.set_courier_online(p_online boolean)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.set_courier_online(p_online); $mishwar$;
revoke all on function public.set_courier_online(boolean) from public,anon;
grant execute on function public.set_courier_online(boolean) to authenticated;

create or replace function public.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_dispatch_offer(p_order_id,p_courier_user_id); $mishwar$;
revoke all on function public.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function public.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function public.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.respond_to_offer(p_offer_id,p_decision); $mishwar$;
revoke all on function public.respond_to_offer(uuid,text) from public,anon;
grant execute on function public.respond_to_offer(uuid,text) to authenticated;

create or replace function public.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.record_courier_emergency(p_reason,p_order_id,p_latitude,p_longitude); $mishwar$;
revoke all on function public.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function public.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.dispatch_next_courier(p_order_id uuid)
returns public.offers language plpgsql security invoker
set search_path=public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_allowed boolean:=false;
  v_offer public.offers;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  v_offer:=private.dispatch_next_courier(p_order_id);
  return v_offer;
end;
$mishwar$;
revoke all on function public.dispatch_next_courier(uuid) from public,anon;
grant execute on function public.dispatch_next_courier(uuid) to authenticated;

create or replace function public.expire_dispatch_offers()
returns integer language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.expire_dispatch_offers(); $mishwar$;
revoke all on function public.expire_dispatch_offers() from public,anon;
grant execute on function public.expire_dispatch_offers() to authenticated;

-- Public, invoker-rights RPC wrappers for core order operations.
create or replace function public.create_store_order(
 p_store_id uuid,p_address_id uuid,p_items jsonb,p_tip_sdg bigint,p_idempotency_key text
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_store_order(p_store_id,p_address_id,p_items,p_tip_sdg,p_idempotency_key); $mishwar$;
revoke all on function public.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function public.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

create or replace function public.transition_order(
 p_order_id uuid,p_expected_status public.order_status,p_next_status public.order_status,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.transition_order(p_order_id,p_expected_status,p_next_status,p_reason); $mishwar$;
revoke all on function public.transition_order(uuid,public.order_status,public.order_status,text) from public,anon;
grant execute on function public.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

create or replace function public.verify_order_handover(p_order_id uuid,p_code text)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_handover(p_order_id,p_code); $mishwar$;
revoke all on function public.verify_order_handover(uuid,text) from public,anon;
grant execute on function public.verify_order_handover(uuid,text) to authenticated;

-- Private receipt bucket. Object names are user_id/order_id/filename.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('mishwar-private','mishwar-private',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
grant usage on schema storage to authenticated;
grant select,insert,delete on storage.objects to authenticated;
grant select on storage.buckets to authenticated;
create policy mishwar_receipt_upload on storage.objects for insert to authenticated
with check(bucket_id='mishwar-private'
  and (storage.foldername(name))[1]=auth.uid()::text
  and exists(select 1 from public.orders o where o.id=((storage.foldername(name))[2])::uuid
    and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy mishwar_receipt_customer_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and exists(select 1 from public.receipts r
  where r.private_path=name and r.uploaded_by=auth.uid()));
create policy mishwar_receipt_merchant_read on storage.objects for select to authenticated
using (
  bucket_id='mishwar-private'
  and (
    exists (
      select 1 from public.receipts r
      join public.orders o on o.id=r.order_id
      join public.stores st on st.id=o.store_id
      where r.private_path=name and st.owner_user_id=auth.uid()
    )
    or (
      public.current_app_role()='staff'
      and exists (
        select 1 from public.staff_permissions p
        where p.staff_user_id=auth.uid()
          and p.area in ('finance','orders')
          and p.can_manage=true
      )
      and exists (
        select 1 from public.receipts r
        join public.orders o on o.id=r.order_id
        where r.private_path=name
          and (
            not exists (select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
            or exists (
              select 1 from public.staff_cities sc
              where sc.staff_user_id=auth.uid() and sc.city_id=o.city_id
            )
          )
      )
    )
  )
);
create policy mishwar_receipt_owner_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and public.current_app_role()='owner');
create policy mishwar_receipt_customer_delete_unregistered on storage.objects for delete to authenticated
using(bucket_id='mishwar-private' and (storage.foldername(name))[1]=auth.uid()::text
  and not exists(select 1 from public.receipts r where r.private_path=name));

-- RLS on every public table. New Supabase projects may not expose tables by default;
-- explicit grants below are intentional and paired with policies.
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','owner_auth','staff_permissions','staff_cities','staff_desks','cities','stores','store_hours','store_payment_profiles','incidents',
    'categories','products','option_groups','options','addresses','courier_profiles','courier_devices',
    'courier_locations','orders','order_items','order_events','offers','ratings','receipts','fraud_events',
    'ledger_accounts','ledger_journals','ledger_lines','statements','statement_payments','payouts','deposits',
    'refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events',
    'complaints','promos','ad_campaigns','badges','loyalty_ledger','notifications','push_subscriptions',
    'settings','audit_logs','jobs','files'
  ] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end; $$;

create policy profiles_read_self_or_owner on public.profiles for select to authenticated
using (id=auth.uid() or public.current_app_role()='owner');
create policy profiles_update_self on public.profiles for update to authenticated
using (id=auth.uid()) with check (id=auth.uid());
create policy profiles_owner_all on public.profiles for all to authenticated
using (public.current_app_role()='owner') with check (public.current_app_role()='owner');
create policy owner_all_staff_permissions on public.staff_permissions for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_staff_cities on public.staff_cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_cities_self_read on public.staff_cities for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_staff_desks on public.staff_desks for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_desks_self_read on public.staff_desks for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_owner_auth on public.owner_auth for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy stores_merchant_insert on public.stores for insert to authenticated with check(owner_user_id=auth.uid() and status='pending' and is_demo=false);
create policy stores_merchant_update on public.stores for update to authenticated using(owner_user_id=auth.uid() and status='pending') with check(owner_user_id=auth.uid() and status='pending');
create policy owner_all_cities on public.cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy cities_public_read on public.cities for select to anon,authenticated using (is_active);
create policy stores_public_read on public.stores for select to anon,authenticated using (status='approved' and is_open and is_demo=false);
create policy stores_owner_read on public.stores for select to authenticated using (owner_user_id=auth.uid() or public.current_app_role()='owner');
create policy stores_owner_all on public.stores for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy store_payment_profile_merchant_read on public.store_payment_profiles for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_insert on public.store_payment_profiles for insert to authenticated with check(not is_verified and exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_update on public.store_payment_profiles for update to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy categories_public_read on public.categories for select to anon,authenticated using (is_active);
create policy categories_merchant_all on public.categories for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy products_public_read on public.products for select to anon,authenticated
using (is_available and is_demo=false and exists(select 1 from public.stores s where s.id=store_id and s.status='approved' and s.is_open and s.is_demo=false));
create policy products_merchant_all on public.products for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_hours_merchant_all on public.store_hours for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy option_groups_merchant_all on public.option_groups for all to authenticated using(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid()));
create policy options_merchant_all on public.options for all to authenticated using(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid()));
create policy addresses_self_all on public.addresses for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy orders_customer_read on public.orders for select to authenticated using(customer_user_id=auth.uid());
create policy orders_customer_insert on public.orders for insert to authenticated with check(customer_user_id=auth.uid() and status='PLACED' and payment_status='pending');
create policy orders_owner_read on public.orders for select to authenticated using(public.current_app_role()='owner');
create policy orders_store_read on public.orders for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy orders_courier_read on public.orders for select to authenticated using(courier_user_id=auth.uid());
create policy orders_offer_read on public.orders for select to authenticated using(exists(select 1 from public.offers f where f.order_id=id and f.courier_user_id=auth.uid() and f.status='offered'));
create policy order_items_read on public.order_items for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy order_items_customer_insert on public.order_items for insert to authenticated with check(exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy order_events_read on public.order_events for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy courier_profile_self_read on public.courier_profiles for select to authenticated using(user_id=auth.uid() or public.current_app_role()='owner');
create policy courier_profile_self_insert on public.courier_profiles for insert to authenticated with check(user_id=auth.uid() and approval_status='pending');
create policy courier_profile_self_update on public.courier_profiles for update to authenticated using(user_id=auth.uid() and approval_status='pending') with check(user_id=auth.uid() and approval_status='pending');
create policy courier_locations_self_insert on public.courier_locations for insert to authenticated with check(courier_user_id=auth.uid() and exists(select 1 from public.courier_profiles cp where cp.user_id=auth.uid() and cp.approval_status='approved'));
create policy offers_self_read on public.offers for select to authenticated using(courier_user_id=auth.uid());
create policy incidents_self_read on public.incidents for select to authenticated using(user_id=auth.uid());
create policy admin_alerts_staff_read on public.admin_alerts for select to authenticated using(
  public.current_app_role()='staff' and exists(select 1 from public.staff_permissions p where p.staff_user_id=auth.uid() and p.area='orders' and (p.can_view or p.can_manage))
  and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
    or exists(select 1 from public.staff_cities sc join public.orders o on o.city_id=sc.city_id where sc.staff_user_id=auth.uid() and o.id=order_id))
);
create policy payouts_self_read on public.payouts for select to authenticated using(courier_user_id=auth.uid());
create policy statements_merchant_read on public.statements for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy statement_payments_merchant_read on public.statement_payments for select to authenticated using(exists(select 1 from public.statements st join public.stores s on s.id=st.store_id where st.id=statement_id and s.owner_user_id=auth.uid()));
create policy notifications_self on public.notifications for select to authenticated using(user_id=auth.uid());
create policy notifications_self_update on public.notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy loyalty_self_read on public.loyalty_ledger for select to authenticated using(user_id=auth.uid());
create policy receipts_customer_read on public.receipts for select to authenticated using(uploaded_by=auth.uid());
create policy receipts_merchant_read on public.receipts for select to authenticated using(exists(select 1 from public.orders o join public.stores s on s.id=o.store_id where o.id=order_id and s.owner_user_id=auth.uid()));
create policy receipts_customer_insert on public.receipts for insert to authenticated with check(uploaded_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.payment_status='pending'));
create policy chat_threads_participant_read on public.chat_threads for select to authenticated using(customer_user_id=auth.uid() or assigned_staff_user_id=auth.uid());
create policy chat_threads_customer_insert on public.chat_threads for insert to authenticated with check(customer_user_id=auth.uid());
create policy chat_messages_participant_read on public.chat_messages for select to authenticated using(exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid())));
create policy chat_messages_participant_insert on public.chat_messages for insert to authenticated with check(sender_user_id=auth.uid() and sender_kind in ('customer','staff') and exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid()) and t.status<>'closed'));
create policy support_tickets_self_read on public.support_tickets for select to authenticated using(opened_by=auth.uid());
create policy support_tickets_self_insert on public.support_tickets for insert to authenticated with check(opened_by=auth.uid());
create policy disputes_self_read on public.disputes for select to authenticated using(opened_by=auth.uid());
create policy disputes_self_insert on public.disputes for insert to authenticated with check(opened_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid()));
create policy staff_permissions_self_read on public.staff_permissions for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_settings on public.settings for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_audit on public.audit_logs for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_accounts on public.ledger_accounts for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_journals on public.ledger_journals for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_lines on public.ledger_lines for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_statements on public.statements for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_payouts on public.payouts for select to authenticated using(public.current_app_role()='owner');

grant select on public.cities,public.stores,public.categories,public.products to anon,authenticated;
grant select on public.profiles,public.addresses,public.orders,public.order_items,public.order_events,
  public.courier_profiles,public.notifications,public.loyalty_ledger to authenticated;
grant insert on public.addresses,public.orders,public.order_events to authenticated;
grant update (display_name,preferred_language) on public.profiles to authenticated;

-- Owner policies for the remaining operational, finance and support tables.
do $$
declare t text;
begin
  foreach t in array array[
    'store_hours','store_payment_profiles','incidents','admin_alerts','categories','products','option_groups','options','courier_profiles','courier_devices','courier_locations','offers','ratings','receipts','fraud_events',
    'statement_payments','deposits','refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events','complaints',
    'promos','ad_campaigns','badges','push_subscriptions','jobs','files','ledger_accounts','ledger_journals','ledger_lines','statements','payouts'
  ] loop
    execute format('create policy owner_all on public.%I for all to authenticated using (public.current_app_role() = ''owner'') with check (public.current_app_role() = ''owner'')', t);
  end loop;
end; $$;

-- Explicit table grants are required on new Supabase projects with Data API auto-exposure disabled.
grant select,insert,update,delete on all tables in schema public to authenticated;
grant usage,select on all sequences in schema public to authenticated;
grant select on public.cities,public.stores,public.categories,public.products to anon;

-- All order writes must pass through private, validated transactional functions.
revoke insert,update,delete on public.orders,public.order_items,public.order_events from authenticated;
revoke insert on public.receipts from authenticated;
 
 then raise exception 'INVALID_DEVICE_FINGERPRINT'; end if;
  select * into v_device from public.courier_devices where courier_user_id=v_actor for update;
  if not found then
    insert into public.courier_devices(courier_user_id,device_fingerprint_hash,approved_at)
    values(v_actor,p_fingerprint_hash,now()) returning * into v_device;
    return jsonb_build_object('status','bound','approved',true);
  end if;
  if v_device.device_fingerprint_hash=p_fingerprint_hash and v_device.approved_at is not null then
    return jsonb_build_object('status','bound','approved',true);
  end if;
  insert into public.courier_device_requests(courier_user_id,device_fingerprint_hash)
  values(v_actor,p_fingerprint_hash)
  on conflict(courier_user_id,device_fingerprint_hash) do update set requested_at=now(),status='pending'
  returning * into v_request;
  return jsonb_build_object('status','pending_approval','approved',false,'request_id',v_request.id);
end;
$mishwar$;
revoke all on function private.bind_courier_device(text) from public,anon;
grant execute on function private.bind_courier_device(text) to authenticated;

create or replace function private.approve_courier_device(p_request_id uuid)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_request public.courier_device_requests;
  v_allowed boolean:=false;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='couriers' and p.can_manage=true) into v_allowed;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DEVICE_APPROVAL_FORBIDDEN'; end if;
  select * into v_request from public.courier_device_requests where id=p_request_id and status='pending' for update;
  if not found then raise exception 'DEVICE_REQUEST_NOT_FOUND'; end if;
  insert into public.courier_devices(courier_user_id,device_fingerprint_hash,approved_at,approved_by)
  values(v_request.courier_user_id,v_request.device_fingerprint_hash,now(),v_actor)
  on conflict(courier_user_id) do update set device_fingerprint_hash=excluded.device_fingerprint_hash,approved_at=now(),approved_by=v_actor;
  update public.courier_device_requests set status='approved',reviewed_at=now(),reviewed_by=v_actor where id=p_request_id;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_DEVICE_APPROVED','courier',v_request.courier_user_id::text,jsonb_build_object('request_id',p_request_id));
  return jsonb_build_object('approved',true,'courier_user_id',v_request.courier_user_id);
end;
$mishwar$;
revoke all on function private.approve_courier_device(uuid) from public,anon;
grant execute on function private.approve_courier_device(uuid) to authenticated;

create or replace function private.set_courier_online(p_online boolean)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='courier' and p.status='active') then raise exception 'COURIER_NOT_ACTIVE'; end if;
  if p_online and not exists(select 1 from public.courier_profiles cp where cp.user_id=v_actor and cp.approval_status='approved' and cp.city_id is not null and cp.last_location_at>=now()-interval '3 minutes') then raise exception 'COURIER_LOCATION_REQUIRED'; end if;
  update public.courier_profiles set is_online=p_online where user_id=v_actor;
  if not found then raise exception 'COURIER_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,case when p_online then 'COURIER_ONLINE' else 'COURIER_OFFLINE' end,'courier',v_actor::text,jsonb_build_object('is_online',p_online));
  return p_online;
end;
$mishwar$;
revoke all on function private.set_courier_online(boolean) from public,anon;
grant execute on function private.set_courier_online(boolean) to authenticated;

create or replace function private.dispatch_next_courier(p_order_id uuid)
returns public.offers
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_order public.orders;
  v_offer public.offers;
  v_courier uuid;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then return null; end if;
  if exists(select 1 from public.offers f where f.order_id=p_order_id and f.status='offered' and f.expires_at>now()) then return null; end if;

  select cp.user_id into v_courier
  from public.courier_profiles cp
  join public.profiles p on p.id=cp.user_id and p.status='active' and p.role='courier'
  join public.stores st on st.id=v_order.store_id
  join lateral (
    select cl.latitude,cl.longitude,cl.recorded_at
    from public.courier_locations cl where cl.courier_user_id=cp.user_id
    order by cl.recorded_at desc limit 1
  ) loc on true
  where cp.city_id=v_order.city_id
    and cp.approval_status='approved'
    and cp.is_online=true
    and cp.last_location_at>=now()-interval '3 minutes'
    and loc.recorded_at>=now()-interval '3 minutes'
    and 6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    ))<=25
    and st.latitude is not null and st.longitude is not null
    and not exists(select 1 from public.orders active
      where active.courier_user_id=cp.user_id and active.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY'))
    and not exists(select 1 from public.offers previous
      where previous.order_id=p_order_id and previous.courier_user_id=cp.user_id)
  order by
    6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    )),
    (select count(*) from public.orders done where done.courier_user_id=cp.user_id and done.status='DELIVERED' and done.created_at>=now()-interval '7 days'),
    cp.created_at
  limit 1;

  if v_courier is null then
    if v_order.updated_at<=now()-interval '10 minutes' then
      insert into public.admin_alerts(order_id,alert_type,message)
      values(p_order_id,'NO_COURIER_ACCEPTED','لم يقبل أي مندوب الطلب خلال 10 دقائق؛ يلزم تدخل الإدارة.')
      on conflict(order_id,alert_type) do nothing;
    end if;
    return null;
  end if;

  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,v_courier,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'AUTO_DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',v_courier));
  return v_offer;
end;
$mishwar$;
revoke all on function private.dispatch_next_courier(uuid) from public,anon,authenticated;

create or replace function private.expire_dispatch_offers()
returns integer
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order uuid;
  v_count integer:=0;
  v_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role not in ('owner','courier') and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;

  for v_order in
    select distinct f.order_id from public.offers f join public.orders o on o.id=f.order_id where f.status='offered' and f.expires_at<=now()
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
  loop
    update public.offers set status='expired',responded_at=now()
    where order_id=v_order and status='offered' and expires_at<=now();
    v_count:=v_count+1;
    perform private.dispatch_next_courier(v_order);
  end loop;

  for v_order in
    select o.id from public.orders o
    where o.status='READY' and o.courier_user_id is null
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
      and not exists(select 1 from public.offers f where f.order_id=o.id and f.status='offered' and f.expires_at>now())
  loop
    perform private.dispatch_next_courier(v_order);
  end loop;
  return v_count;
end;
$mishwar$;
revoke all on function private.expire_dispatch_offers() from public,anon;
grant execute on function private.expire_dispatch_offers() to authenticated;

create or replace function private.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_offer public.offers;
  v_allowed boolean:=false;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=(select city_id from public.orders where id=p_order_id)))) into v_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_NOT_READY_FOR_DISPATCH'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=p_courier_user_id and p.role='courier' and p.status='active' and cp.approval_status='approved' and cp.is_online=true) then
    raise exception 'COURIER_NOT_AVAILABLE';
  end if;
  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,p_courier_user_id,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',p_courier_user_id));
  return v_offer;
end;
$mishwar$;
revoke all on function private.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function private.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function private.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_offer public.offers;
  v_order public.orders;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_decision not in ('accepted','declined') then raise exception 'INVALID_OFFER_DECISION'; end if;
  select * into v_offer from public.offers where id=p_offer_id and courier_user_id=v_actor for update;
  if not found then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status<>'offered' then raise exception 'OFFER_ALREADY_RESPONDED'; end if;
  if v_offer.expires_at<=now() then
    update public.offers set status='expired',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'reason','OFFER_EXPIRED');
  end if;
  if p_decision='declined' then
    update public.offers set status='declined',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'offer_id',p_offer_id);
  end if;
  select * into v_order from public.orders where id=v_offer.order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_ALREADY_ASSIGNED'; end if;
  update public.orders set courier_user_id=v_actor,status='ASSIGNED' where id=v_order.id returning * into v_order;
  update public.offers set status='accepted',responded_at=now() where id=p_offer_id;
  update public.offers set status='expired',responded_at=now() where order_id=v_order.id and id<>p_offer_id and status='offered';
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,'READY','ASSIGNED',v_actor,'Courier accepted dispatch offer');
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_ACCEPTED','order',v_order.id::text,jsonb_build_object('offer_id',p_offer_id));
  return jsonb_build_object('accepted',true,'order_id',v_order.id,'status',v_order.status);
end;
$mishwar$;
revoke all on function private.respond_to_offer(uuid,text) from public,anon;
grant execute on function private.respond_to_offer(uuid,text) to authenticated;

create or replace function private.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid(); v_incident uuid; v_active_order uuid;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_reason is null or length(trim(p_reason))<3 then raise exception 'INCIDENT_REASON_REQUIRED'; end if;
  if p_order_id is not null and not exists(select 1 from public.orders o where o.id=p_order_id and o.courier_user_id=v_actor and o.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY')) then raise exception 'INCIDENT_ORDER_NOT_ASSIGNED'; end if;
  if p_order_id is null then select id into v_active_order from public.orders where courier_user_id=v_actor and status in ('ASSIGNED','PICKED_UP','ON_THE_WAY') order by updated_at desc limit 1; end if;
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.incidents(user_id,order_id,reason,latitude,longitude)
  values(v_actor,coalesce(p_order_id,v_active_order),left(trim(p_reason),500),p_latitude,p_longitude) returning id into v_incident;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_EMERGENCY_REPORTED','incident',v_incident::text,jsonb_build_object('order_id',p_order_id));
  return v_incident;
end;
$mishwar$;
revoke all on function private.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function private.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.set_courier_online(p_online boolean)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.set_courier_online(p_online); $mishwar$;
revoke all on function public.set_courier_online(boolean) from public,anon;
grant execute on function public.set_courier_online(boolean) to authenticated;

create or replace function public.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_dispatch_offer(p_order_id,p_courier_user_id); $mishwar$;
revoke all on function public.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function public.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function public.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.respond_to_offer(p_offer_id,p_decision); $mishwar$;
revoke all on function public.respond_to_offer(uuid,text) from public,anon;
grant execute on function public.respond_to_offer(uuid,text) to authenticated;

create or replace function public.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.record_courier_emergency(p_reason,p_order_id,p_latitude,p_longitude); $mishwar$;
revoke all on function public.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function public.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.dispatch_next_courier(p_order_id uuid)
returns public.offers language plpgsql security invoker
set search_path=public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_allowed boolean:=false;
  v_offer public.offers;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  v_offer:=private.dispatch_next_courier(p_order_id);
  return v_offer;
end;
$mishwar$;
revoke all on function public.dispatch_next_courier(uuid) from public,anon;
grant execute on function public.dispatch_next_courier(uuid) to authenticated;

create or replace function public.expire_dispatch_offers()
returns integer language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.expire_dispatch_offers(); $mishwar$;
revoke all on function public.expire_dispatch_offers() from public,anon;
grant execute on function public.expire_dispatch_offers() to authenticated;

-- Public, invoker-rights RPC wrappers for core order operations.
create or replace function public.create_store_order(
 p_store_id uuid,p_address_id uuid,p_items jsonb,p_tip_sdg bigint,p_idempotency_key text
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_store_order(p_store_id,p_address_id,p_items,p_tip_sdg,p_idempotency_key); $mishwar$;
revoke all on function public.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function public.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

create or replace function public.transition_order(
 p_order_id uuid,p_expected_status public.order_status,p_next_status public.order_status,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.transition_order(p_order_id,p_expected_status,p_next_status,p_reason); $mishwar$;
revoke all on function public.transition_order(uuid,public.order_status,public.order_status,text) from public,anon;
grant execute on function public.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

create or replace function public.verify_order_handover(p_order_id uuid,p_code text)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_handover(p_order_id,p_code); $mishwar$;
revoke all on function public.verify_order_handover(uuid,text) from public,anon;
grant execute on function public.verify_order_handover(uuid,text) to authenticated;

-- Private receipt bucket. Object names are user_id/order_id/filename.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('mishwar-private','mishwar-private',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
grant usage on schema storage to authenticated;
grant select,insert,delete on storage.objects to authenticated;
grant select on storage.buckets to authenticated;
create policy mishwar_receipt_upload on storage.objects for insert to authenticated
with check(bucket_id='mishwar-private'
  and (storage.foldername(name))[1]=auth.uid()::text
  and exists(select 1 from public.orders o where o.id=((storage.foldername(name))[2])::uuid
    and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy mishwar_receipt_customer_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and exists(select 1 from public.receipts r
  where r.private_path=name and r.uploaded_by=auth.uid()));
create policy mishwar_receipt_merchant_read on storage.objects for select to authenticated
using (
  bucket_id='mishwar-private'
  and (
    exists (
      select 1 from public.receipts r
      join public.orders o on o.id=r.order_id
      join public.stores st on st.id=o.store_id
      where r.private_path=name and st.owner_user_id=auth.uid()
    )
    or (
      public.current_app_role()='staff'
      and exists (
        select 1 from public.staff_permissions p
        where p.staff_user_id=auth.uid()
          and p.area in ('finance','orders')
          and p.can_manage=true
      )
      and exists (
        select 1 from public.receipts r
        join public.orders o on o.id=r.order_id
        where r.private_path=name
          and (
            not exists (select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
            or exists (
              select 1 from public.staff_cities sc
              where sc.staff_user_id=auth.uid() and sc.city_id=o.city_id
            )
          )
      )
    )
  )
);
create policy mishwar_receipt_owner_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and public.current_app_role()='owner');
create policy mishwar_receipt_customer_delete_unregistered on storage.objects for delete to authenticated
using(bucket_id='mishwar-private' and (storage.foldername(name))[1]=auth.uid()::text
  and not exists(select 1 from public.receipts r where r.private_path=name));

-- RLS on every public table. New Supabase projects may not expose tables by default;
-- explicit grants below are intentional and paired with policies.
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','owner_auth','staff_permissions','staff_cities','staff_desks','cities','stores','store_hours','store_payment_profiles','incidents',
    'categories','products','option_groups','options','addresses','courier_profiles','courier_devices',
    'courier_locations','orders','order_items','order_events','offers','ratings','receipts','fraud_events',
    'ledger_accounts','ledger_journals','ledger_lines','statements','statement_payments','payouts','deposits',
    'refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events',
    'complaints','promos','ad_campaigns','badges','loyalty_ledger','notifications','push_subscriptions',
    'settings','audit_logs','jobs','files'
  ] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end; $$;

create policy profiles_read_self_or_owner on public.profiles for select to authenticated
using (id=auth.uid() or public.current_app_role()='owner');
create policy profiles_update_self on public.profiles for update to authenticated
using (id=auth.uid()) with check (id=auth.uid());
create policy profiles_owner_all on public.profiles for all to authenticated
using (public.current_app_role()='owner') with check (public.current_app_role()='owner');
create policy owner_all_staff_permissions on public.staff_permissions for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_staff_cities on public.staff_cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_cities_self_read on public.staff_cities for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_staff_desks on public.staff_desks for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_desks_self_read on public.staff_desks for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_owner_auth on public.owner_auth for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy stores_merchant_insert on public.stores for insert to authenticated with check(owner_user_id=auth.uid() and status='pending' and is_demo=false);
create policy stores_merchant_update on public.stores for update to authenticated using(owner_user_id=auth.uid() and status='pending') with check(owner_user_id=auth.uid() and status='pending');
create policy owner_all_cities on public.cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy cities_public_read on public.cities for select to anon,authenticated using (is_active);
create policy stores_public_read on public.stores for select to anon,authenticated using (status='approved' and is_open and is_demo=false);
create policy stores_owner_read on public.stores for select to authenticated using (owner_user_id=auth.uid() or public.current_app_role()='owner');
create policy stores_owner_all on public.stores for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy store_payment_profile_merchant_read on public.store_payment_profiles for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_insert on public.store_payment_profiles for insert to authenticated with check(not is_verified and exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_update on public.store_payment_profiles for update to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy categories_public_read on public.categories for select to anon,authenticated using (is_active);
create policy categories_merchant_all on public.categories for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy products_public_read on public.products for select to anon,authenticated
using (is_available and is_demo=false and exists(select 1 from public.stores s where s.id=store_id and s.status='approved' and s.is_open and s.is_demo=false));
create policy products_merchant_all on public.products for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_hours_merchant_all on public.store_hours for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy option_groups_merchant_all on public.option_groups for all to authenticated using(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid()));
create policy options_merchant_all on public.options for all to authenticated using(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid()));
create policy addresses_self_all on public.addresses for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy orders_customer_read on public.orders for select to authenticated using(customer_user_id=auth.uid());
create policy orders_customer_insert on public.orders for insert to authenticated with check(customer_user_id=auth.uid() and status='PLACED' and payment_status='pending');
create policy orders_owner_read on public.orders for select to authenticated using(public.current_app_role()='owner');
create policy orders_store_read on public.orders for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy orders_courier_read on public.orders for select to authenticated using(courier_user_id=auth.uid());
create policy orders_offer_read on public.orders for select to authenticated using(exists(select 1 from public.offers f where f.order_id=id and f.courier_user_id=auth.uid() and f.status='offered'));
create policy order_items_read on public.order_items for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy order_items_customer_insert on public.order_items for insert to authenticated with check(exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy order_events_read on public.order_events for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy courier_profile_self_read on public.courier_profiles for select to authenticated using(user_id=auth.uid() or public.current_app_role()='owner');
create policy courier_profile_self_insert on public.courier_profiles for insert to authenticated with check(user_id=auth.uid() and approval_status='pending');
create policy courier_profile_self_update on public.courier_profiles for update to authenticated using(user_id=auth.uid() and approval_status='pending') with check(user_id=auth.uid() and approval_status='pending');
create policy courier_locations_self_insert on public.courier_locations for insert to authenticated with check(courier_user_id=auth.uid() and exists(select 1 from public.courier_profiles cp where cp.user_id=auth.uid() and cp.approval_status='approved'));
create policy offers_self_read on public.offers for select to authenticated using(courier_user_id=auth.uid());
create policy incidents_self_read on public.incidents for select to authenticated using(user_id=auth.uid());
create policy admin_alerts_staff_read on public.admin_alerts for select to authenticated using(
  public.current_app_role()='staff' and exists(select 1 from public.staff_permissions p where p.staff_user_id=auth.uid() and p.area='orders' and (p.can_view or p.can_manage))
  and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
    or exists(select 1 from public.staff_cities sc join public.orders o on o.city_id=sc.city_id where sc.staff_user_id=auth.uid() and o.id=order_id))
);
create policy payouts_self_read on public.payouts for select to authenticated using(courier_user_id=auth.uid());
create policy statements_merchant_read on public.statements for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy statement_payments_merchant_read on public.statement_payments for select to authenticated using(exists(select 1 from public.statements st join public.stores s on s.id=st.store_id where st.id=statement_id and s.owner_user_id=auth.uid()));
create policy notifications_self on public.notifications for select to authenticated using(user_id=auth.uid());
create policy notifications_self_update on public.notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy loyalty_self_read on public.loyalty_ledger for select to authenticated using(user_id=auth.uid());
create policy receipts_customer_read on public.receipts for select to authenticated using(uploaded_by=auth.uid());
create policy receipts_merchant_read on public.receipts for select to authenticated using(exists(select 1 from public.orders o join public.stores s on s.id=o.store_id where o.id=order_id and s.owner_user_id=auth.uid()));
create policy receipts_customer_insert on public.receipts for insert to authenticated with check(uploaded_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.payment_status='pending'));
create policy chat_threads_participant_read on public.chat_threads for select to authenticated using(customer_user_id=auth.uid() or assigned_staff_user_id=auth.uid());
create policy chat_threads_customer_insert on public.chat_threads for insert to authenticated with check(customer_user_id=auth.uid());
create policy chat_messages_participant_read on public.chat_messages for select to authenticated using(exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid())));
create policy chat_messages_participant_insert on public.chat_messages for insert to authenticated with check(sender_user_id=auth.uid() and sender_kind in ('customer','staff') and exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid()) and t.status<>'closed'));
create policy support_tickets_self_read on public.support_tickets for select to authenticated using(opened_by=auth.uid());
create policy support_tickets_self_insert on public.support_tickets for insert to authenticated with check(opened_by=auth.uid());
create policy disputes_self_read on public.disputes for select to authenticated using(opened_by=auth.uid());
create policy disputes_self_insert on public.disputes for insert to authenticated with check(opened_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid()));
create policy staff_permissions_self_read on public.staff_permissions for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_settings on public.settings for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_audit on public.audit_logs for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_accounts on public.ledger_accounts for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_journals on public.ledger_journals for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_lines on public.ledger_lines for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_statements on public.statements for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_payouts on public.payouts for select to authenticated using(public.current_app_role()='owner');

grant select on public.cities,public.stores,public.categories,public.products to anon,authenticated;
grant select on public.profiles,public.addresses,public.orders,public.order_items,public.order_events,
  public.courier_profiles,public.notifications,public.loyalty_ledger to authenticated;
grant insert on public.addresses,public.orders,public.order_events to authenticated;
grant update (display_name,preferred_language) on public.profiles to authenticated;

-- Owner policies for the remaining operational, finance and support tables.
do $$
declare t text;
begin
  foreach t in array array[
    'store_hours','store_payment_profiles','incidents','admin_alerts','categories','products','option_groups','options','courier_profiles','courier_devices','courier_locations','offers','ratings','receipts','fraud_events',
    'statement_payments','deposits','refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events','complaints',
    'promos','ad_campaigns','badges','push_subscriptions','jobs','files','ledger_accounts','ledger_journals','ledger_lines','statements','payouts'
  ] loop
    execute format('create policy owner_all on public.%I for all to authenticated using (public.current_app_role() = ''owner'') with check (public.current_app_role() = ''owner'')', t);
  end loop;
end; $$;

-- Explicit table grants are required on new Supabase projects with Data API auto-exposure disabled.
grant select,insert,update,delete on all tables in schema public to authenticated;
grant usage,select on all sequences in schema public to authenticated;
grant select on public.cities,public.stores,public.categories,public.products to anon;

-- All order writes must pass through private, validated transactional functions.
revoke insert,update,delete on public.orders,public.order_items,public.order_events from authenticated;
revoke insert on public.receipts from authenticated;
 
),
  status text not null default 'pending' check(status in ('pending','approved','rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  unique(courier_user_id,device_fingerprint_hash)
);
create index courier_device_requests_pending_idx on public.courier_device_requests(status,requested_at);

create table public.courier_locations (
  id bigint generated always as identity primary key,
  courier_user_id uuid not null references public.courier_profiles(user_id) on delete cascade,
  latitude double precision not null,
  longitude double precision not null,
  accuracy_m double precision,
  recorded_at timestamptz not null default now()
);
create index courier_locations_recent_idx on public.courier_locations(courier_user_id,recorded_at desc);

create or replace function public.touch_courier_location_profile()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
as $mishwar$
begin
  update public.courier_profiles set last_location_at=new.recorded_at where user_id=new.courier_user_id;
  return new;
end;
$mishwar$;
revoke all on function public.touch_courier_location_profile() from public,anon,authenticated;
create trigger courier_location_updates_profile after insert on public.courier_locations
for each row execute function public.touch_courier_location_profile();

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number bigint generated always as identity unique,
  customer_user_id uuid not null references public.profiles(id),
  store_id uuid references public.stores(id),
  courier_user_id uuid references public.courier_profiles(user_id),
  city_id uuid not null references public.cities(id),
  address_id uuid references public.addresses(id),
  delivery_address_snapshot jsonb not null default '{}'::jsonb,
  store_name_snapshot text not null default '',
  order_type text not null default 'store' check (order_type in ('store','errand','family')),
  status public.order_status not null default 'PLACED',
  payment_status public.payment_status not null default 'pending',
  payment_details_snapshot jsonb not null default '{}'::jsonb,
  currency text not null default 'SDG' check(currency='SDG'),
  items_subtotal_sdg bigint not null default 0 check(items_subtotal_sdg >= 0),
  delivery_fee_sdg bigint not null default 0 check(delivery_fee_sdg >= 0),
  tip_sdg bigint not null default 0 check(tip_sdg >= 0),
  abroad_fee_sdg bigint not null default 0 check(abroad_fee_sdg >= 0),
  total_sdg bigint not null default 0 check(total_sdg >= 0),
  courier_percent integer not null default 40 check(courier_percent between 0 and 100),
  courier_share_sdg bigint not null default 0 check(courier_share_sdg >= 0),
  platform_share_sdg bigint not null default 0 check(platform_share_sdg >= 0),
  expected_delivery_at timestamptz,
  needs_review boolean not null default false,
  handover_code_hash text,
  handover_verified_at timestamptz,
  handover_attempts integer not null default 0 check(handover_attempts between 0 and 20),
  tracking_token_hash text unique,
  recipient_name text,
  recipient_phone text,
  gift_note text,
  pickup_latitude double precision,
  pickup_longitude double precision,
  dropoff_latitude double precision,
  dropoff_longitude double precision,
  distance_km numeric(6,1),
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(customer_user_id,idempotency_key),
  check(courier_share_sdg + platform_share_sdg = delivery_fee_sdg)
);
create index orders_customer_created_idx on public.orders(customer_user_id,created_at desc);
create index orders_store_status_idx on public.orders(store_id,status,created_at);
create index orders_courier_status_idx on public.orders(courier_user_id,status,created_at);
create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id),
  product_name_snapshot text not null,
  quantity integer not null check(quantity between 1 and 100),
  unit_price_sdg bigint not null check(unit_price_sdg >= 0),
  options_snapshot jsonb not null default '[]'::jsonb,
  line_total_sdg bigint not null check(line_total_sdg >= 0)
);
create table public.order_events (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id) on delete cascade,
  from_status public.order_status,
  to_status public.order_status not null,
  actor_user_id uuid references public.profiles(id),
  reason text,
  created_at timestamptz not null default now()
);
create index order_events_order_idx on public.order_events(order_id,id);

create table public.offers (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  courier_user_id uuid not null references public.courier_profiles(user_id),
  status text not null default 'offered' check(status in ('offered','accepted','declined','expired','cancelled')),
  expires_at timestamptz not null,
  responded_at timestamptz,
  created_at timestamptz not null default now()
);
create index offers_courier_pending_idx on public.offers(courier_user_id,status,expires_at);
create unique index offers_order_courier_unique on public.offers(order_id,courier_user_id);
create table public.ratings (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  author_user_id uuid not null references public.profiles(id),
  target_user_id uuid references public.profiles(id),
  store_id uuid references public.stores(id),
  score smallint not null check(score between 1 and 5),
  comment text,
  created_at timestamptz not null default now()
);
create table public.receipts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id),
  private_path text not null,
  sha256_hash text not null,
  perceptual_hash text,
  transaction_reference text not null unique,
  amount_sdg bigint not null check(amount_sdg > 0),
  verification_status text not null default 'pending' check(verification_status in ('pending','verified','rejected')),
  created_at timestamptz not null default now(),
  unique(sha256_hash)
);
create table public.fraud_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id),
  event_type text not null,
  severity text not null default 'warning' check(severity in ('info','warning','critical')),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table public.ledger_accounts (
  code text primary key,
  name_ar text not null,
  normal_balance text not null check(normal_balance in ('debit','credit'))
);
create table public.ledger_journals (
  id uuid primary key default gen_random_uuid(),
  event_type text not null,
  reference_id text not null,
  description text not null,
  posted_at timestamptz not null default now(),
  created_by uuid references public.profiles(id),
  unique(event_type,reference_id)
);
create table public.ledger_lines (
  id bigint generated always as identity primary key,
  journal_id uuid not null references public.ledger_journals(id) on delete restrict,
  account_code text not null references public.ledger_accounts(code),
  debit_sdg bigint not null default 0 check(debit_sdg >= 0),
  credit_sdg bigint not null default 0 check(credit_sdg >= 0),
  check ((debit_sdg = 0) <> (credit_sdg = 0))
);
create index ledger_lines_journal_idx on public.ledger_lines(journal_id);
create table public.statements (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  period_start date not null,
  period_end date not null,
  amount_due_sdg bigint not null check(amount_due_sdg >= 0),
  status text not null default 'unpaid' check(status in ('unpaid','pending_review','paid','rejected','overdue')),
  due_at timestamptz,
  created_at timestamptz not null default now(),
  unique(store_id,period_start,period_end)
);
create table public.statement_payments (
  id uuid primary key default gen_random_uuid(),
  statement_id uuid not null references public.statements(id),
  receipt_path text not null,
  reference text not null,
  amount_sdg bigint not null check(amount_sdg > 0),
  status text not null default 'pending' check(status in ('pending','received','rejected')),
  created_at timestamptz not null default now()
);
create table public.payouts (
  id uuid primary key default gen_random_uuid(),
  courier_user_id uuid not null references public.courier_profiles(user_id),
  amount_sdg bigint not null check(amount_sdg >= 0),
  period_start timestamptz not null,
  period_end timestamptz not null,
  status text not null default 'pending' check(status in ('pending','sent','disputed','cancelled')),
  transfer_reference text,
  sent_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.deposits (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  amount_sdg bigint not null check(amount_sdg >= 0),
  balance_sdg bigint not null check(balance_sdg between 0 and amount_sdg),
  created_at timestamptz not null default now()
);
create table public.refunds (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  amount_sdg bigint not null check(amount_sdg > 0),
  reason text not null,
  status text not null default 'pending' check(status in ('pending','approved','paid','rejected')),
  proof_path text,
  created_at timestamptz not null default now()
);
create table public.reconciliations (
  id uuid primary key default gen_random_uuid(),
  uploaded_by uuid not null references public.profiles(id),
  source_file_path text not null,
  total_rows integer not null default 0,
  matched_rows integer not null default 0,
  unmatched_rows integer not null default 0,
  status text not null default 'pending' check(status in ('pending','completed','failed')),
  created_at timestamptz not null default now()
);

create table public.chat_threads (
  id uuid primary key default gen_random_uuid(),
  customer_user_id uuid references public.profiles(id),
  assigned_staff_user_id uuid references public.profiles(id),
  department text not null check(department in ('reception','disputes','finance','stores','couriers','marketing')),
  city_id uuid references public.cities(id),
  status text not null default 'open' check(status in ('open','waiting_human','closed')),
  created_at timestamptz not null default now()
);
create table public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.chat_threads(id) on delete cascade,
  sender_user_id uuid references public.profiles(id),
  sender_kind text not null check(sender_kind in ('customer','staff','owner','ai','system')),
  body text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid references public.chat_threads(id),
  order_id uuid references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  status text not null default 'open' check(status in ('open','assigned','resolved','closed')),
  created_at timestamptz not null default now()
);
create table public.incidents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  order_id uuid references public.orders(id),
  reason text not null,
  latitude double precision,
  longitude double precision,
  status text not null default 'open' check(status in ('open','acknowledged','resolved')),
  created_at timestamptz not null default now(),
  check(latitude is null or latitude between -90 and 90),
  check(longitude is null or longitude between -180 and 180)
);
create index incidents_open_idx on public.incidents(status,created_at desc);
create table public.admin_alerts (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  alert_type text not null,
  message text not null,
  status text not null default 'open' check(status in ('open','acknowledged','resolved')),
  created_at timestamptz not null default now(),
  unique(order_id,alert_type)
);
create index admin_alerts_open_idx on public.admin_alerts(status,created_at desc);
create table public.disputes (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  status text not null default 'open' check(status in ('open','investigating','proposed','resolved','rejected')),
  resolution text,
  created_at timestamptz not null default now()
);
create table public.dispute_events (
  id bigint generated always as identity primary key,
  dispute_id uuid not null references public.disputes(id) on delete cascade,
  actor_user_id uuid references public.profiles(id),
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table public.complaints (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id),
  opened_by uuid not null references public.profiles(id),
  subject text not null,
  details text not null,
  status text not null default 'open',
  created_at timestamptz not null default now()
);
create table public.promos (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  discount_type text not null check(discount_type in ('fixed','percent','free_delivery')),
  value integer not null default 0 check(value >= 0),
  starts_at timestamptz,
  ends_at timestamptz,
  max_uses integer,
  uses_count integer not null default 0,
  is_active boolean not null default true
);
create table public.ad_campaigns (
  id uuid primary key default gen_random_uuid(),
  store_id uuid references public.stores(id),
  title text not null,
  placement text not null check(placement in ('home_banner','category_top')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  budget_sdg bigint not null check(budget_sdg >= 0),
  status text not null default 'pending'
);
create table public.badges (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id),
  badge_type text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  is_active boolean not null default true
);
create table public.loyalty_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id),
  order_id uuid references public.orders(id),
  points_delta integer not null,
  reason text not null,
  created_at timestamptz not null default now()
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text not null unique,
  subscription jsonb not null,
  created_at timestamptz not null default now()
);
create table public.settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);
create table public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id),
  action text not null,
  target_type text not null,
  target_id text,
  before_data jsonb,
  after_data jsonb,
  ip_address inet,
  created_at timestamptz not null default now()
);
create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  job_type text not null,
  payload jsonb not null default '{}'::jsonb,
  run_at timestamptz not null,
  attempts integer not null default 0,
  status text not null default 'pending' check(status in ('pending','running','done','failed')),
  created_at timestamptz not null default now()
);
create table public.files (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references public.profiles(id),
  bucket text not null,
  object_path text not null unique,
  mime_type text not null,
  size_bytes bigint not null check(size_bytes > 0),
  purpose text not null check(purpose in ('receipt','identity','licence','prescription','delivery_proof','other')),
  is_private boolean not null default true,
  created_at timestamptz not null default now()
);

-- Deferred integrity constraint: a journal cannot commit unless it has at least two balanced lines.
create or replace function public.check_ledger_journal_balance() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_journal uuid;
  v_count integer;
  v_debits numeric;
  v_credits numeric;
begin
  if tg_table_name='ledger_journals' then v_journal := new.id;
  else v_journal := new.journal_id; end if;
  select count(*),coalesce(sum(debit_sdg),0),coalesce(sum(credit_sdg),0)
    into v_count,v_debits,v_credits
    from public.ledger_lines where journal_id=v_journal;
  if v_count < 2 or v_debits <> v_credits then
    raise exception 'LEDGER_JOURNAL_UNBALANCED';
  end if;
  return null;
end;
$$;
create constraint trigger ledger_journal_must_balance
after insert on public.ledger_journals
deferrable initially deferred for each row execute function public.check_ledger_journal_balance();
create constraint trigger ledger_lines_must_balance
after insert on public.ledger_lines
deferrable initially deferred for each row execute function public.check_ledger_journal_balance();

-- Timestamp maintenance.
create or replace function public.set_updated_at() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin new.updated_at = now(); return new; end; $$;
create trigger profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();
create trigger stores_updated_at before update on public.stores for each row execute function public.set_updated_at();
create trigger orders_updated_at before update on public.orders for each row execute function public.set_updated_at();

-- Append-only records cannot be edited or deleted by ordinary application paths.
create or replace function public.reject_immutable_mutation() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin raise exception 'IMMUTABLE_RECORD'; end; $$;
create trigger order_events_immutable before update or delete on public.order_events for each row execute function public.reject_immutable_mutation();
create trigger audit_logs_immutable before update or delete on public.audit_logs for each row execute function public.reject_immutable_mutation();
create trigger ledger_journals_immutable before update or delete on public.ledger_journals for each row execute function public.reject_immutable_mutation();
create trigger ledger_lines_immutable before update or delete on public.ledger_lines for each row execute function public.reject_immutable_mutation();

-- Only JWT app_metadata is trusted for privileged roles; user_metadata is deliberately never consulted.
create or replace function public.current_app_role() returns text
language sql stable security invoker
set search_path=pg_catalog,auth,public,pg_temp
as $fn$
  select case
    when coalesce(auth.jwt()->'app_metadata'->>'role','customer')='owner'
      and coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then 'owner_unverified'
    else coalesce(auth.jwt()->'app_metadata'->>'role','customer')
  end;
$fn$;

create or replace function public.guard_store_payment_profile() returns trigger
language plpgsql set search_path = public, pg_temp as $fn$
declare v_bank_fields_changed boolean := false;
begin
  if tg_op='INSERT' then
    if new.is_verified and current_user not in ('postgres','supabase_admin')
       and public.current_app_role()<>'owner'
       and coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then
      raise exception 'PAYMENT_PROFILE_REQUIRES_OWNER_VERIFICATION';
    end if;
  else
    v_bank_fields_changed := (new.bank_name,new.account_name,new.account_number,new.transfer_instructions)
       is distinct from (old.bank_name,old.account_name,old.account_number,old.transfer_instructions);
    if v_bank_fields_changed then
      new.is_verified := false;
      new.verified_at := null;
    end if;
    if new.is_verified is distinct from old.is_verified and not v_bank_fields_changed
       and current_user not in ('postgres','supabase_admin')
       and public.current_app_role()<>'owner'
       and coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then
      raise exception 'PAYMENT_PROFILE_VERIFICATION_FORBIDDEN';
    end if;
  end if;
  new.updated_at := now();
  return new;
end; $fn$;
create trigger store_payment_profile_guard before insert or update on public.store_payment_profiles
for each row execute function public.guard_store_payment_profile();

-- Profile bootstrap: role is always customer. User metadata is used only for a display name.
create or replace function public.handle_new_auth_user() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles(id,role,status,display_name,phone_e164)
  values (
    new.id,
    'customer',
    case when new.email_confirmed_at is not null or new.phone_confirmed_at is not null then 'active'::public.account_status else 'pending'::public.account_status end,
    coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''), nullif(new.email,''), nullif(new.phone,''), 'مستخدم'),
    nullif(new.phone,'')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_auth_user() from public, anon, authenticated;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.sync_auth_verification_status() returns trigger
language plpgsql security definer
set search_path=public,pg_temp
as $mishwar$
begin
  if new.email_confirmed_at is not null or new.phone_confirmed_at is not null then
    update public.profiles set status='active'
    where id=new.id and role='customer' and status='pending';
  end if;
  return new;
end;
$mishwar$;
revoke all on function public.sync_auth_verification_status() from public,anon,authenticated;
drop trigger if exists on_auth_user_verified on auth.users;
create trigger on_auth_user_verified after update of email_confirmed_at,phone_confirmed_at on auth.users
for each row execute function public.sync_auth_verification_status();

create or replace function public.prevent_profile_role_change() returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.role <> old.role and current_user not in ('postgres','supabase_admin')
     and public.current_app_role() <> 'owner'
     and coalesce(current_setting('request.jwt.claim.role', true),'') <> 'service_role' then
    raise exception 'ROLE_CHANGE_FORBIDDEN';
  end if;
  return new;
end;
$$;
create trigger profiles_role_guard before update on public.profiles
for each row execute function public.prevent_profile_role_change();

-- Atomic optimistic-lock state transition. The private SECURITY DEFINER function
-- is narrowly scoped, validates the caller and never accepts a client-supplied actor id.
create or replace function private.post_order_delivery_ledger(p_order_id uuid)
returns uuid
language plpgsql security definer
set search_path=pg_catalog,public,private,pg_temp
as $mishwar$
declare
  v_order public.orders;
  v_journal uuid;
  v_receivable bigint;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'DELIVERED' then raise exception 'ORDER_NOT_DELIVERED'; end if;
  select id into v_journal from public.ledger_journals where event_type='ORDER_DELIVERED' and reference_id=p_order_id::text;
  if found then return v_journal; end if;
  v_receivable:=v_order.delivery_fee_sdg+v_order.tip_sdg;
  if v_receivable<=0 then return null; end if;
  insert into public.ledger_journals(event_type,reference_id,description,created_by)
  values('ORDER_DELIVERED',p_order_id::text,'تسوية حصة التوصيل ومستحقات المندوب للطلب '||v_order.order_number,v_order.courier_user_id)
  returning id into v_journal;
  insert into public.ledger_lines(journal_id,account_code,debit_sdg,credit_sdg)
  values
    (v_journal,'STORE_RECEIVABLE',v_receivable,0),
    (v_journal,'PLATFORM_DELIVERY_SHARE',0,v_order.platform_share_sdg),
    (v_journal,'COURIER_PAYABLE',0,v_order.courier_share_sdg+v_order.tip_sdg);
  return v_journal;
end;
$mishwar$;
revoke all on function private.post_order_delivery_ledger(uuid) from public,anon,authenticated;

create or replace function private.require_owner_mfa()
returns void
language plpgsql stable
set search_path=pg_catalog,auth,private,pg_temp
as $mishwar$
begin
  if coalesce(auth.jwt()->>'aal','aal1')<>'aal2' then raise exception 'OWNER_MFA_REQUIRED'; end if;
end;
$mishwar$;
revoke all on function private.require_owner_mfa() from public,anon,authenticated;

create or replace function private.transition_order(
  p_order_id uuid,
  p_expected_status public.order_status,
  p_next_status public.order_status,
  p_reason text default null
) returns public.orders
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_order public.orders;
  v_actor uuid := auth.uid();
  v_role text := coalesce(auth.jwt() -> 'app_metadata' ->> 'role','customer');
  v_store_owner boolean := false;
  v_staff_allowed boolean := false;
  v_allowed boolean := false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status <> p_expected_status then raise exception 'ORDER_STATE_CONFLICT'; end if;

  select exists(select 1 from public.stores s where s.id=v_order.store_id and s.owner_user_id=v_actor)
    into v_store_owner;
  select exists(
    select 1 from public.staff_permissions p
    where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
      and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id))
  ) into v_staff_allowed;

  v_allowed := case
    when v_role='owner' or (v_role='staff' and v_staff_allowed) then
      case p_expected_status
        when 'PLACED' then p_next_status in ('ACCEPTED','REJECTED','CANCELLED','EXPIRED')
        when 'ACCEPTED' then p_next_status in ('PREPARING','CANCELLED')
        when 'PREPARING' then p_next_status in ('READY','CANCELLED')
        when 'READY' then p_next_status in ('ASSIGNED','CANCELLED')
        when 'ASSIGNED' then p_next_status in ('PICKED_UP','CANCELLED')
        when 'PICKED_UP' then p_next_status='ON_THE_WAY'
        when 'ON_THE_WAY' then p_next_status='DELIVERED'
        else false end
    when v_store_owner then
      (p_expected_status='PLACED' and p_next_status in ('ACCEPTED','REJECTED'))
      or (p_expected_status='ACCEPTED' and p_next_status='PREPARING')
      or (p_expected_status='PREPARING' and p_next_status='READY')
    when v_order.courier_user_id=v_actor then
      (p_expected_status='ASSIGNED' and p_next_status='PICKED_UP')
      or (p_expected_status='PICKED_UP' and p_next_status='ON_THE_WAY')
      or (p_expected_status='ON_THE_WAY' and p_next_status='DELIVERED' and v_order.handover_verified_at is not null)
    when v_order.customer_user_id=v_actor then
      (p_expected_status='PLACED' and p_next_status='CANCELLED')
    else false end;

  if not v_allowed then raise exception 'ORDER_TRANSITION_FORBIDDEN'; end if;
  if p_expected_status='PLACED' and p_next_status='ACCEPTED' and v_order.payment_status <> 'verified'
  then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
  if p_next_status='DELIVERED' and v_order.handover_verified_at is null
  then raise exception 'HANDOVER_QR_REQUIRED'; end if;

  update public.orders set status=p_next_status
   where id=p_order_id and status=p_expected_status returning * into v_order;
  if not found then raise exception 'ORDER_STATE_CONFLICT'; end if;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
   values(p_order_id,p_expected_status,p_next_status,v_actor,p_reason);
  if p_next_status='DELIVERED' then perform private.post_order_delivery_ledger(p_order_id); end if;
  return v_order;
end;
$$;
revoke all on function private.transition_order(uuid,public.order_status,public.order_status,text) from public, anon;
grant execute on function private.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

-- Verify the one-time handover code. Five invalid attempts mark the order for review.
create or replace function private.verify_order_handover(p_order_id uuid,p_code text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_order public.orders;
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_code is null or p_code !~ '^[0-9]{4}$' then raise exception 'INVALID_HANDOVER_CODE'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.courier_user_id is distinct from v_actor or v_order.status <> 'ON_THE_WAY'
  then raise exception 'HANDOVER_FORBIDDEN'; end if;
  if v_order.handover_verified_at is not null then return true; end if;
  if v_order.handover_attempts >= 5 then raise exception 'HANDOVER_LOCKED'; end if;
  if v_order.handover_code_hash is null or v_order.handover_code_hash <> encode(digest(p_code,'sha256'),'hex') then
    update public.orders set handover_attempts=handover_attempts+1,
      needs_review=(handover_attempts+1 >= 5) where id=p_order_id;
    return false;
  end if;
  update public.orders set handover_verified_at=now() where id=p_order_id;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
    values(p_order_id,'ON_THE_WAY','ON_THE_WAY',v_actor,'QR/OTP handover verified');
  return true;
end;
$$;
revoke all on function private.verify_order_handover(uuid,text) from public, anon;
grant execute on function private.verify_order_handover(uuid,text) to authenticated;

-- Server-side store checkout. Prices and delivery shares are recalculated from trusted database rows.
create or replace function private.create_store_order(
  p_store_id uuid,
  p_address_id uuid,
  p_items jsonb,
  p_tip_sdg bigint,
  p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_store public.stores;
  v_payment public.store_payment_profiles;
  v_address public.addresses;
  v_city public.cities;
  v_item record;
  v_price bigint;
  v_name text;
  v_subtotal bigint := 0;
  v_minimum bigint := 0;
  v_straight_km double precision;
  v_distance_km numeric(6,1);
  v_fee bigint;
  v_courier_percent integer;
  v_courier_share bigint;
  v_platform_share bigint;
  v_total bigint;
  v_code_bytes bytea;
  v_code_int integer;
  v_code text;
  v_order public.orders;
  v_existing public.orders;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.role='customer' and p.status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_tip_sdg is null or p_tip_sdg < 0 or p_tip_sdg > 100000000 then raise exception 'INVALID_TIP'; end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) < 8 or length(p_idempotency_key) > 120 then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'INVALID_ORDER_ITEMS';
  end if;

  select * into v_existing from public.orders
    where customer_user_id=v_actor and idempotency_key=p_idempotency_key for update;
  if found then
    v_code := null;
    if v_existing.status not in ('DELIVERED','REJECTED','CANCELLED','EXPIRED')
       and v_existing.handover_verified_at is null then
      v_code_bytes := gen_random_bytes(4);
      v_code_int := 1000 + mod(
        get_byte(v_code_bytes,0)::bigint*16777216 +
        get_byte(v_code_bytes,1)::bigint*65536 +
        get_byte(v_code_bytes,2)::bigint*256 +
        get_byte(v_code_bytes,3)::bigint, 9000
      )::integer;
      v_code := lpad(v_code_int::text,4,'0');
      update public.orders set handover_code_hash=encode(digest(v_code,'sha256'),'hex'),handover_attempts=0
       where id=v_existing.id;
    end if;
    return jsonb_build_object(
      'order_id',v_existing.id,'order_number',v_existing.order_number,'replayed',true,
      'handover_code',v_code,'items_subtotal_sdg',v_existing.items_subtotal_sdg,
      'delivery_fee_sdg',v_existing.delivery_fee_sdg,'tip_sdg',v_existing.tip_sdg,
      'total_sdg',v_existing.total_sdg,'courier_percent',v_existing.courier_percent,
      'courier_share_sdg',v_existing.courier_share_sdg,'platform_share_sdg',v_existing.platform_share_sdg
    );
  end if;

  select * into v_store from public.stores
    where id=p_store_id and status='approved' and is_open=true and is_demo=false for share;
  if not found then raise exception 'STORE_NOT_AVAILABLE'; end if;
  select * into v_payment from public.store_payment_profiles where store_id=v_store.id and is_verified=true;
  if not found or coalesce(trim(v_payment.bank_name),'')='' or coalesce(trim(v_payment.account_number),'')='' then
    raise exception 'STORE_PAYMENT_DETAILS_MISSING';
  end if;
  select * into v_address from public.addresses where id=p_address_id and user_id=v_actor;
  if not found then raise exception 'ADDRESS_NOT_FOUND'; end if;
  select * into v_city from public.cities where id=v_store.city_id and is_active=true;
  if not found then raise exception 'CITY_NOT_AVAILABLE'; end if;
  if v_store.latitude is null or v_store.longitude is null then raise exception 'STORE_LOCATION_UNAVAILABLE'; end if;

  for v_item in
    select * from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  loop
    if v_item.product_id is null or v_item.quantity is null or v_item.quantity < 1 or v_item.quantity > 100 then
      raise exception 'INVALID_ORDER_ITEM';
    end if;
    select p.price_sdg,p.name_ar into v_price,v_name
      from public.products p
      where p.id=v_item.product_id and p.store_id=p_store_id and p.is_available=true and p.is_demo=false;
    if not found then raise exception 'PRODUCT_NOT_AVAILABLE'; end if;
    v_subtotal := v_subtotal + v_price * v_item.quantity;
  end loop;

  v_minimum := greatest(v_store.minimum_order_sdg,v_city.minimum_order_sdg);
  if v_subtotal < v_minimum then raise exception 'MINIMUM_ORDER_NOT_MET'; end if;

  v_straight_km := 6371.0 * acos(least(1.0,greatest(-1.0,
    sin(radians(v_store.latitude))*sin(radians(v_address.latitude)) +
    cos(radians(v_store.latitude))*cos(radians(v_address.latitude)) *
    cos(radians(v_store.longitude-v_address.longitude))
  )));
  v_distance_km := round((v_straight_km * 1.3)::numeric,1);
  if v_distance_km > 25 then raise exception 'MAX_DELIVERY_DISTANCE_EXCEEDED'; end if;

  if v_distance_km <= 3 then v_fee:=10000;
  elsif v_distance_km <= 5 then v_fee:=15000;
  elsif v_distance_km <= 8 then v_fee:=22000;
  elsif v_distance_km <= 12 then v_fee:=27000;
  elsif v_distance_km <= 15 then v_fee:=32000;
  else v_fee:=32000 + ceil(v_distance_km-15)::bigint*3000;
  end if;
  if v_distance_km <= 5 then v_courier_percent:=40;
  elsif v_distance_km <= 12 then v_courier_percent:=50;
  else v_courier_percent:=60;
  end if;
  v_courier_share := (v_fee * v_courier_percent) / 100;
  v_platform_share := v_fee - v_courier_share;
  v_total := v_subtotal + v_fee + p_tip_sdg;

  v_code_bytes := gen_random_bytes(4);
  v_code_int := 1000 + mod(
    get_byte(v_code_bytes,0)::bigint*16777216 +
    get_byte(v_code_bytes,1)::bigint*65536 +
    get_byte(v_code_bytes,2)::bigint*256 +
    get_byte(v_code_bytes,3)::bigint, 9000
  )::integer;
  v_code := lpad(v_code_int::text,4,'0');

  insert into public.orders(
    customer_user_id,store_id,city_id,address_id,delivery_address_snapshot,store_name_snapshot,order_type,status,payment_status,payment_details_snapshot,
    items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,courier_percent,
    courier_share_sdg,platform_share_sdg,distance_km,handover_code_hash,idempotency_key
  ) values (
    v_actor,v_store.id,v_store.city_id,v_address.id,
    jsonb_build_object('label',v_address.label,'address_text',v_address.address_text,'building',v_address.building,'floor',v_address.floor,'notes',v_address.notes,'latitude',v_address.latitude,'longitude',v_address.longitude),
    v_store.name,'store','PLACED','pending',jsonb_build_object('bank_name',v_payment.bank_name,'account_name',v_payment.account_name,'account_number',v_payment.account_number,'instructions',v_payment.transfer_instructions),
    v_subtotal,v_fee,p_tip_sdg,v_total,v_courier_percent,
    v_courier_share,v_platform_share,v_distance_km,encode(digest(v_code,'sha256'),'hex'),p_idempotency_key
  ) returning * into v_order;

  for v_item in
    select * from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
  loop
    select p.price_sdg,p.name_ar into v_price,v_name
      from public.products p
      where p.id=v_item.product_id and p.store_id=p_store_id and p.is_available=true and p.is_demo=false;
    insert into public.order_items(order_id,product_id,product_name_snapshot,quantity,unit_price_sdg,line_total_sdg)
    values(v_order.id,v_item.product_id,v_name,v_item.quantity,v_price,v_price*v_item.quantity);
  end loop;

  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,null,'PLACED',v_actor,'Customer checkout');
  return jsonb_build_object(
    'order_id',v_order.id,'order_number',v_order.order_number,'replayed',false,
    'handover_code',v_code,'distance_km',v_distance_km,'items_subtotal_sdg',v_subtotal,
    'delivery_fee_sdg',v_fee,'tip_sdg',p_tip_sdg,'total_sdg',v_total,
    'courier_percent',v_courier_percent,'courier_share_sdg',v_courier_share,
    'platform_share_sdg',v_platform_share,'payment_status','pending',
    'payment_details',jsonb_build_object('bank_name',v_payment.bank_name,'account_name',v_payment.account_name,'account_number',v_payment.account_number,'instructions',v_payment.transfer_instructions)
  );
end;
$$;
revoke all on function private.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function private.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

-- Receipt registration and merchant payment verification are atomic and audited.
create or replace function private.register_receipt(
  p_order_id uuid,p_private_path text,p_sha256_hash text,p_transaction_reference text,p_amount_sdg bigint
) returns jsonb
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,storage,pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
  v_order public.orders;
  v_receipt_id uuid;
  v_strikes integer;
  v_blocked boolean := false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_private_path is null or p_private_path not like v_actor::text||'/'||p_order_id::text||'/%' then raise exception 'INVALID_RECEIPT_PATH'; end if;
  if p_sha256_hash is null or length(p_sha256_hash)<>64 or lower(p_sha256_hash) ~ '[^0-9a-f]' then raise exception 'INVALID_RECEIPT_HASH'; end if;
  if p_transaction_reference is null or length(trim(p_transaction_reference)) not between 3 and 120 then raise exception 'INVALID_TRANSACTION_REFERENCE'; end if;
  if p_amount_sdg is null or p_amount_sdg<=0 then raise exception 'INVALID_RECEIPT_AMOUNT'; end if;
  if not exists(select 1 from storage.objects o where o.bucket_id='mishwar-private' and o.name=p_private_path) then raise exception 'RECEIPT_FILE_NOT_FOUND'; end if;

  select * into v_order from public.orders where id=p_order_id and customer_user_id=v_actor for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.status<>'PLACED' or v_order.payment_status not in ('pending','rejected') then raise exception 'ORDER_NOT_AWAITING_PAYMENT'; end if;
  if p_amount_sdg<>v_order.total_sdg then raise exception 'RECEIPT_AMOUNT_MISMATCH'; end if;

  begin
    insert into public.receipts(order_id,uploaded_by,private_path,sha256_hash,transaction_reference,amount_sdg)
    values(p_order_id,v_actor,p_private_path,lower(p_sha256_hash),trim(p_transaction_reference),p_amount_sdg)
    returning id into v_receipt_id;
  exception when unique_violation then
    insert into public.fraud_events(user_id,event_type,severity,details)
    values(v_actor,'DUPLICATE_RECEIPT','critical',jsonb_build_object('order_id',p_order_id,'transaction_reference',p_transaction_reference,'sha256_hash',lower(p_sha256_hash)));
    select count(*) into v_strikes from public.fraud_events
      where user_id=v_actor and event_type='DUPLICATE_RECEIPT' and created_at>now()-interval '30 days';
    if v_strikes>=3 then update public.profiles set status='blocked' where id=v_actor; v_blocked:=true; end if;
    insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
    values(v_actor,'DUPLICATE_RECEIPT_REJECTED','order',p_order_id::text,jsonb_build_object('strikes',v_strikes,'blocked',v_blocked));
    return jsonb_build_object('accepted',false,'reason','DUPLICATE_RECEIPT','strikes',v_strikes,'blocked',v_blocked);
  end;

  if v_order.payment_status='rejected' then update public.orders set payment_status='pending' where id=p_order_id; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'RECEIPT_UPLOADED','order',p_order_id::text,jsonb_build_object('receipt_id',v_receipt_id,'amount_sdg',p_amount_sdg));
  return jsonb_build_object('accepted',true,'receipt_id',v_receipt_id,'verification_status','pending');
end;
$mishwar$;

create or replace function private.verify_order_payment(
  p_order_id uuid,p_receipt_id uuid,p_decision text,p_reason text default null
) returns public.orders
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_receipt public.receipts;
  v_store_owner boolean:=false;
  v_staff_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_decision not in ('verified','rejected') then raise exception 'INVALID_PAYMENT_DECISION'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  select exists(select 1 from public.stores s where s.id=v_order.store_id and s.owner_user_id=v_actor) into v_store_owner;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area in ('finance','orders') and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id))) into v_staff_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not v_store_owner and not (v_role='staff' and v_staff_allowed) then raise exception 'PAYMENT_VERIFICATION_FORBIDDEN'; end if;
  if v_order.status<>'PLACED' or v_order.payment_status not in ('pending','rejected') then raise exception 'ORDER_NOT_AWAITING_PAYMENT'; end if;
  select * into v_receipt from public.receipts where id=p_receipt_id and order_id=p_order_id and verification_status='pending' for update;
  if not found then raise exception 'RECEIPT_NOT_FOUND'; end if;

  update public.receipts set verification_status=p_decision where id=p_receipt_id;
  update public.orders set payment_status=p_decision::public.payment_status where id=p_order_id returning * into v_order;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(p_order_id,v_order.status,v_order.status,v_actor,'Payment '||p_decision||coalesce(': '||left(p_reason,300),''));
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,before_data,after_data)
  values(v_actor,'PAYMENT_'||upper(p_decision),'order',p_order_id::text,
    jsonb_build_object('payment_status',v_receipt.verification_status),
    jsonb_build_object('payment_status',p_decision,'receipt_id',p_receipt_id,'reason',left(p_reason,300)));
  return v_order;
end;
$mishwar$;

create or replace function private.verify_store_payment_profile(p_store_id uuid)
returns boolean
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or coalesce(auth.jwt()->'app_metadata'->>'role','')<>'owner'
     or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='owner' and p.status='active') then raise exception 'OWNER_REQUIRED'; end if;
  perform private.require_owner_mfa();
  update public.store_payment_profiles set is_verified=true,verified_at=now() where store_id=p_store_id;
  if not found then raise exception 'PAYMENT_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'STORE_PAYMENT_PROFILE_VERIFIED','store',p_store_id::text,jsonb_build_object('verified',true));
  return true;
end;
$mishwar$;

revoke all on function private.register_receipt(uuid,text,text,text,bigint) from public,anon;
grant execute on function private.register_receipt(uuid,text,text,text,bigint) to authenticated;
revoke all on function private.verify_order_payment(uuid,uuid,text,text) from public,anon;
grant execute on function private.verify_order_payment(uuid,uuid,text,text) to authenticated;
revoke all on function private.verify_store_payment_profile(uuid) from public,anon;
grant execute on function private.verify_store_payment_profile(uuid) to authenticated;

create or replace function public.register_receipt(
 p_order_id uuid,p_private_path text,p_sha256_hash text,p_transaction_reference text,p_amount_sdg bigint
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.register_receipt(p_order_id,p_private_path,p_sha256_hash,p_transaction_reference,p_amount_sdg); $mishwar$;
revoke all on function public.register_receipt(uuid,text,text,text,bigint) from public,anon;
grant execute on function public.register_receipt(uuid,text,text,text,bigint) to authenticated;

create or replace function public.verify_order_payment(
 p_order_id uuid,p_receipt_id uuid,p_decision text,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_payment(p_order_id,p_receipt_id,p_decision,p_reason); $mishwar$;
revoke all on function public.verify_order_payment(uuid,uuid,text,text) from public,anon;
grant execute on function public.verify_order_payment(uuid,uuid,text,text) to authenticated;

create or replace function public.verify_store_payment_profile(p_store_id uuid)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_store_payment_profile(p_store_id); $mishwar$;
revoke all on function public.verify_store_payment_profile(uuid) from public,anon;
grant execute on function public.verify_store_payment_profile(uuid) to authenticated;

create or replace function private.set_courier_online(p_online boolean)
returns boolean language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid();
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.role='courier' and p.status='active') then raise exception 'COURIER_NOT_ACTIVE'; end if;
  if p_online and not exists(select 1 from public.courier_profiles cp where cp.user_id=v_actor and cp.approval_status='approved' and cp.city_id is not null and cp.last_location_at>=now()-interval '3 minutes') then raise exception 'COURIER_LOCATION_REQUIRED'; end if;
  update public.courier_profiles set is_online=p_online where user_id=v_actor;
  if not found then raise exception 'COURIER_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,case when p_online then 'COURIER_ONLINE' else 'COURIER_OFFLINE' end,'courier',v_actor::text,jsonb_build_object('is_online',p_online));
  return p_online;
end;
$mishwar$;
revoke all on function private.set_courier_online(boolean) from public,anon;
grant execute on function private.set_courier_online(boolean) to authenticated;

create or replace function private.dispatch_next_courier(p_order_id uuid)
returns public.offers
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_order public.orders;
  v_offer public.offers;
  v_courier uuid;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then return null; end if;
  if exists(select 1 from public.offers f where f.order_id=p_order_id and f.status='offered' and f.expires_at>now()) then return null; end if;

  select cp.user_id into v_courier
  from public.courier_profiles cp
  join public.profiles p on p.id=cp.user_id and p.status='active' and p.role='courier'
  join public.stores st on st.id=v_order.store_id
  join lateral (
    select cl.latitude,cl.longitude,cl.recorded_at
    from public.courier_locations cl where cl.courier_user_id=cp.user_id
    order by cl.recorded_at desc limit 1
  ) loc on true
  where cp.city_id=v_order.city_id
    and cp.approval_status='approved'
    and cp.is_online=true
    and cp.last_location_at>=now()-interval '3 minutes'
    and loc.recorded_at>=now()-interval '3 minutes'
    and 6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    ))<=25
    and st.latitude is not null and st.longitude is not null
    and not exists(select 1 from public.orders active
      where active.courier_user_id=cp.user_id and active.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY'))
    and not exists(select 1 from public.offers previous
      where previous.order_id=p_order_id and previous.courier_user_id=cp.user_id)
  order by
    6371.0*2*asin(sqrt(
      power(sin(radians(st.latitude-loc.latitude)/2),2)+
      cos(radians(st.latitude))*cos(radians(loc.latitude))*
      power(sin(radians(st.longitude-loc.longitude)/2),2)
    )),
    (select count(*) from public.orders done where done.courier_user_id=cp.user_id and done.status='DELIVERED' and done.created_at>=now()-interval '7 days'),
    cp.created_at
  limit 1;

  if v_courier is null then
    if v_order.updated_at<=now()-interval '10 minutes' then
      insert into public.admin_alerts(order_id,alert_type,message)
      values(p_order_id,'NO_COURIER_ACCEPTED','لم يقبل أي مندوب الطلب خلال 10 دقائق؛ يلزم تدخل الإدارة.')
      on conflict(order_id,alert_type) do nothing;
    end if;
    return null;
  end if;

  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,v_courier,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'AUTO_DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',v_courier));
  return v_offer;
end;
$mishwar$;
revoke all on function private.dispatch_next_courier(uuid) from public,anon,authenticated;

create or replace function private.expire_dispatch_offers()
returns integer
language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order uuid;
  v_count integer:=0;
  v_allowed boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role not in ('owner','courier') and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;

  for v_order in
    select distinct f.order_id from public.offers f join public.orders o on o.id=f.order_id where f.status='offered' and f.expires_at<=now()
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
  loop
    update public.offers set status='expired',responded_at=now()
    where order_id=v_order and status='offered' and expires_at<=now();
    v_count:=v_count+1;
    perform private.dispatch_next_courier(v_order);
  end loop;

  for v_order in
    select o.id from public.orders o
    where o.status='READY' and o.courier_user_id is null
      and (v_role<>'staff' or not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
        or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=o.city_id))
      and not exists(select 1 from public.offers f where f.order_id=o.id and f.status='offered' and f.expires_at>now())
  loop
    perform private.dispatch_next_courier(v_order);
  end loop;
  return v_count;
end;
$mishwar$;
revoke all on function private.expire_dispatch_offers() from public,anon;
grant execute on function private.expire_dispatch_offers() to authenticated;

create or replace function private.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_order public.orders;
  v_offer public.offers;
  v_allowed boolean:=false;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
    and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
      or exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=(select city_id from public.orders where id=p_order_id)))) into v_allowed;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_NOT_READY_FOR_DISPATCH'; end if;
  if not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=p_courier_user_id and p.role='courier' and p.status='active' and cp.approval_status='approved' and cp.is_online=true) then
    raise exception 'COURIER_NOT_AVAILABLE';
  end if;
  insert into public.offers(order_id,courier_user_id,expires_at)
  values(p_order_id,p_courier_user_id,now()+interval '60 seconds')
  returning * into v_offer;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_CREATED','order',p_order_id::text,jsonb_build_object('offer_id',v_offer.id,'courier_user_id',p_courier_user_id));
  return v_offer;
end;
$mishwar$;
revoke all on function private.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function private.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function private.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_offer public.offers;
  v_order public.orders;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_decision not in ('accepted','declined') then raise exception 'INVALID_OFFER_DECISION'; end if;
  select * into v_offer from public.offers where id=p_offer_id and courier_user_id=v_actor for update;
  if not found then raise exception 'OFFER_NOT_FOUND'; end if;
  if v_offer.status<>'offered' then raise exception 'OFFER_ALREADY_RESPONDED'; end if;
  if v_offer.expires_at<=now() then
    update public.offers set status='expired',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'reason','OFFER_EXPIRED');
  end if;
  if p_decision='declined' then
    update public.offers set status='declined',responded_at=now() where id=p_offer_id;
    perform private.dispatch_next_courier(v_offer.order_id);
    return jsonb_build_object('accepted',false,'offer_id',p_offer_id);
  end if;
  select * into v_order from public.orders where id=v_offer.order_id for update;
  if not found or v_order.status<>'READY' or v_order.courier_user_id is not null then raise exception 'ORDER_ALREADY_ASSIGNED'; end if;
  update public.orders set courier_user_id=v_actor,status='ASSIGNED' where id=v_order.id returning * into v_order;
  update public.offers set status='accepted',responded_at=now() where id=p_offer_id;
  update public.offers set status='expired',responded_at=now() where order_id=v_order.id and id<>p_offer_id and status='offered';
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.order_events(order_id,from_status,to_status,actor_user_id,reason)
  values(v_order.id,'READY','ASSIGNED',v_actor,'Courier accepted dispatch offer');
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'DISPATCH_OFFER_ACCEPTED','order',v_order.id::text,jsonb_build_object('offer_id',p_offer_id));
  return jsonb_build_object('accepted',true,'order_id',v_order.id,'status',v_order.status);
end;
$mishwar$;
revoke all on function private.respond_to_offer(uuid,text) from public,anon;
grant execute on function private.respond_to_offer(uuid,text) to authenticated;

create or replace function private.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language plpgsql security definer
set search_path=pg_catalog,public,auth,private,pg_temp
as $mishwar$
declare v_actor uuid:=auth.uid(); v_incident uuid; v_active_order uuid;
begin
  if v_actor is null or not exists(select 1 from public.profiles p join public.courier_profiles cp on cp.user_id=p.id
    where p.id=v_actor and p.role='courier' and p.status='active' and cp.approval_status='approved') then raise exception 'COURIER_NOT_APPROVED'; end if;
  if p_reason is null or length(trim(p_reason))<3 then raise exception 'INCIDENT_REASON_REQUIRED'; end if;
  if p_order_id is not null and not exists(select 1 from public.orders o where o.id=p_order_id and o.courier_user_id=v_actor and o.status in ('ASSIGNED','PICKED_UP','ON_THE_WAY')) then raise exception 'INCIDENT_ORDER_NOT_ASSIGNED'; end if;
  if p_order_id is null then select id into v_active_order from public.orders where courier_user_id=v_actor and status in ('ASSIGNED','PICKED_UP','ON_THE_WAY') order by updated_at desc limit 1; end if;
  update public.courier_profiles set is_online=false where user_id=v_actor;
  insert into public.incidents(user_id,order_id,reason,latitude,longitude)
  values(v_actor,coalesce(p_order_id,v_active_order),left(trim(p_reason),500),p_latitude,p_longitude) returning id into v_incident;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_EMERGENCY_REPORTED','incident',v_incident::text,jsonb_build_object('order_id',p_order_id));
  return v_incident;
end;
$mishwar$;
revoke all on function private.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function private.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.set_courier_online(p_online boolean)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.set_courier_online(p_online); $mishwar$;
revoke all on function public.set_courier_online(boolean) from public,anon;
grant execute on function public.set_courier_online(boolean) to authenticated;

create or replace function public.create_dispatch_offer(p_order_id uuid,p_courier_user_id uuid)
returns public.offers language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_dispatch_offer(p_order_id,p_courier_user_id); $mishwar$;
revoke all on function public.create_dispatch_offer(uuid,uuid) from public,anon;
grant execute on function public.create_dispatch_offer(uuid,uuid) to authenticated;

create or replace function public.respond_to_offer(p_offer_id uuid,p_decision text)
returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.respond_to_offer(p_offer_id,p_decision); $mishwar$;
revoke all on function public.respond_to_offer(uuid,text) from public,anon;
grant execute on function public.respond_to_offer(uuid,text) to authenticated;

create or replace function public.record_courier_emergency(p_reason text,p_order_id uuid default null,p_latitude double precision default null,p_longitude double precision default null)
returns uuid language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.record_courier_emergency(p_reason,p_order_id,p_latitude,p_longitude); $mishwar$;
revoke all on function public.record_courier_emergency(text,uuid,double precision,double precision) from public,anon;
grant execute on function public.record_courier_emergency(text,uuid,double precision,double precision) to authenticated;

create or replace function public.dispatch_next_courier(p_order_id uuid)
returns public.offers language plpgsql security invoker
set search_path=public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid:=auth.uid();
  v_role text:=coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_allowed boolean:=false;
  v_offer public.offers;
begin
  if v_actor is null or not exists(select 1 from public.profiles p where p.id=v_actor and p.status='active' and p.role::text=v_role) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select exists(select 1 from public.staff_permissions p where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true) into v_allowed;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;
  v_offer:=private.dispatch_next_courier(p_order_id);
  return v_offer;
end;
$mishwar$;
revoke all on function public.dispatch_next_courier(uuid) from public,anon;
grant execute on function public.dispatch_next_courier(uuid) to authenticated;

create or replace function public.expire_dispatch_offers()
returns integer language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.expire_dispatch_offers(); $mishwar$;
revoke all on function public.expire_dispatch_offers() from public,anon;
grant execute on function public.expire_dispatch_offers() to authenticated;

-- Public, invoker-rights RPC wrappers for core order operations.
create or replace function public.create_store_order(
 p_store_id uuid,p_address_id uuid,p_items jsonb,p_tip_sdg bigint,p_idempotency_key text
) returns jsonb language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.create_store_order(p_store_id,p_address_id,p_items,p_tip_sdg,p_idempotency_key); $mishwar$;
revoke all on function public.create_store_order(uuid,uuid,jsonb,bigint,text) from public,anon;
grant execute on function public.create_store_order(uuid,uuid,jsonb,bigint,text) to authenticated;

create or replace function public.transition_order(
 p_order_id uuid,p_expected_status public.order_status,p_next_status public.order_status,p_reason text default null
) returns public.orders language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.transition_order(p_order_id,p_expected_status,p_next_status,p_reason); $mishwar$;
revoke all on function public.transition_order(uuid,public.order_status,public.order_status,text) from public,anon;
grant execute on function public.transition_order(uuid,public.order_status,public.order_status,text) to authenticated;

create or replace function public.verify_order_handover(p_order_id uuid,p_code text)
returns boolean language sql security invoker set search_path=public,private,pg_temp
as $mishwar$ select private.verify_order_handover(p_order_id,p_code); $mishwar$;
revoke all on function public.verify_order_handover(uuid,text) from public,anon;
grant execute on function public.verify_order_handover(uuid,text) to authenticated;

-- Private receipt bucket. Object names are user_id/order_id/filename.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('mishwar-private','mishwar-private',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
grant usage on schema storage to authenticated;
grant select,insert,delete on storage.objects to authenticated;
grant select on storage.buckets to authenticated;
create policy mishwar_receipt_upload on storage.objects for insert to authenticated
with check(bucket_id='mishwar-private'
  and (storage.foldername(name))[1]=auth.uid()::text
  and exists(select 1 from public.orders o where o.id=((storage.foldername(name))[2])::uuid
    and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy mishwar_receipt_customer_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and exists(select 1 from public.receipts r
  where r.private_path=name and r.uploaded_by=auth.uid()));
create policy mishwar_receipt_merchant_read on storage.objects for select to authenticated
using (
  bucket_id='mishwar-private'
  and (
    exists (
      select 1 from public.receipts r
      join public.orders o on o.id=r.order_id
      join public.stores st on st.id=o.store_id
      where r.private_path=name and st.owner_user_id=auth.uid()
    )
    or (
      public.current_app_role()='staff'
      and exists (
        select 1 from public.staff_permissions p
        where p.staff_user_id=auth.uid()
          and p.area in ('finance','orders')
          and p.can_manage=true
      )
      and exists (
        select 1 from public.receipts r
        join public.orders o on o.id=r.order_id
        where r.private_path=name
          and (
            not exists (select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
            or exists (
              select 1 from public.staff_cities sc
              where sc.staff_user_id=auth.uid() and sc.city_id=o.city_id
            )
          )
      )
    )
  )
);
create policy mishwar_receipt_owner_read on storage.objects for select to authenticated
using(bucket_id='mishwar-private' and public.current_app_role()='owner');
create policy mishwar_receipt_customer_delete_unregistered on storage.objects for delete to authenticated
using(bucket_id='mishwar-private' and (storage.foldername(name))[1]=auth.uid()::text
  and not exists(select 1 from public.receipts r where r.private_path=name));

-- RLS on every public table. New Supabase projects may not expose tables by default;
-- explicit grants below are intentional and paired with policies.
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','owner_auth','staff_permissions','staff_cities','staff_desks','cities','stores','store_hours','store_payment_profiles','incidents',
    'categories','products','option_groups','options','addresses','courier_profiles','courier_devices',
    'courier_locations','orders','order_items','order_events','offers','ratings','receipts','fraud_events',
    'ledger_accounts','ledger_journals','ledger_lines','statements','statement_payments','payouts','deposits',
    'refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events',
    'complaints','promos','ad_campaigns','badges','loyalty_ledger','notifications','push_subscriptions',
    'settings','audit_logs','jobs','files'
  ] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end; $$;

create policy profiles_read_self_or_owner on public.profiles for select to authenticated
using (id=auth.uid() or public.current_app_role()='owner');
create policy profiles_update_self on public.profiles for update to authenticated
using (id=auth.uid()) with check (id=auth.uid());
create policy profiles_owner_all on public.profiles for all to authenticated
using (public.current_app_role()='owner') with check (public.current_app_role()='owner');
create policy owner_all_staff_permissions on public.staff_permissions for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_staff_cities on public.staff_cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_cities_self_read on public.staff_cities for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_staff_desks on public.staff_desks for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy staff_desks_self_read on public.staff_desks for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_owner_auth on public.owner_auth for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy stores_merchant_insert on public.stores for insert to authenticated with check(owner_user_id=auth.uid() and status='pending' and is_demo=false);
create policy stores_merchant_update on public.stores for update to authenticated using(owner_user_id=auth.uid() and status='pending') with check(owner_user_id=auth.uid() and status='pending');
create policy owner_all_cities on public.cities for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy cities_public_read on public.cities for select to anon,authenticated using (is_active);
create policy stores_public_read on public.stores for select to anon,authenticated using (status='approved' and is_open and is_demo=false);
create policy stores_owner_read on public.stores for select to authenticated using (owner_user_id=auth.uid() or public.current_app_role()='owner');
create policy stores_owner_all on public.stores for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy store_payment_profile_merchant_read on public.store_payment_profiles for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_insert on public.store_payment_profiles for insert to authenticated with check(not is_verified and exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_payment_profile_merchant_update on public.store_payment_profiles for update to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy categories_public_read on public.categories for select to anon,authenticated using (is_active);
create policy categories_merchant_all on public.categories for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy products_public_read on public.products for select to anon,authenticated
using (is_available and is_demo=false and exists(select 1 from public.stores s where s.id=store_id and s.status='approved' and s.is_open and s.is_demo=false));
create policy products_merchant_all on public.products for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy store_hours_merchant_all on public.store_hours for all to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy option_groups_merchant_all on public.option_groups for all to authenticated using(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.products p join public.stores s on s.id=p.store_id where p.id=product_id and s.owner_user_id=auth.uid()));
create policy options_merchant_all on public.options for all to authenticated using(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid())) with check(exists(select 1 from public.option_groups g join public.products p on p.id=g.product_id join public.stores s on s.id=p.store_id where g.id=group_id and s.owner_user_id=auth.uid()));
create policy addresses_self_all on public.addresses for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy orders_customer_read on public.orders for select to authenticated using(customer_user_id=auth.uid());
create policy orders_customer_insert on public.orders for insert to authenticated with check(customer_user_id=auth.uid() and status='PLACED' and payment_status='pending');
create policy orders_owner_read on public.orders for select to authenticated using(public.current_app_role()='owner');
create policy orders_store_read on public.orders for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy orders_courier_read on public.orders for select to authenticated using(courier_user_id=auth.uid());
create policy orders_offer_read on public.orders for select to authenticated using(exists(select 1 from public.offers f where f.order_id=id and f.courier_user_id=auth.uid() and f.status='offered'));
create policy order_items_read on public.order_items for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy order_items_customer_insert on public.order_items for insert to authenticated with check(exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.status='PLACED'));
create policy order_events_read on public.order_events for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id));
create policy courier_profile_self_read on public.courier_profiles for select to authenticated using(user_id=auth.uid() or public.current_app_role()='owner');
create policy courier_profile_self_insert on public.courier_profiles for insert to authenticated with check(user_id=auth.uid() and approval_status='pending');
create policy courier_profile_self_update on public.courier_profiles for update to authenticated using(user_id=auth.uid() and approval_status='pending') with check(user_id=auth.uid() and approval_status='pending');
create policy courier_locations_self_insert on public.courier_locations for insert to authenticated with check(courier_user_id=auth.uid() and exists(select 1 from public.courier_profiles cp where cp.user_id=auth.uid() and cp.approval_status='approved'));
create policy offers_self_read on public.offers for select to authenticated using(courier_user_id=auth.uid());
create policy incidents_self_read on public.incidents for select to authenticated using(user_id=auth.uid());
create policy admin_alerts_staff_read on public.admin_alerts for select to authenticated using(
  public.current_app_role()='staff' and exists(select 1 from public.staff_permissions p where p.staff_user_id=auth.uid() and p.area='orders' and (p.can_view or p.can_manage))
  and (not exists(select 1 from public.staff_cities sc where sc.staff_user_id=auth.uid())
    or exists(select 1 from public.staff_cities sc join public.orders o on o.city_id=sc.city_id where sc.staff_user_id=auth.uid() and o.id=order_id))
);
create policy payouts_self_read on public.payouts for select to authenticated using(courier_user_id=auth.uid());
create policy statements_merchant_read on public.statements for select to authenticated using(exists(select 1 from public.stores s where s.id=store_id and s.owner_user_id=auth.uid()));
create policy statement_payments_merchant_read on public.statement_payments for select to authenticated using(exists(select 1 from public.statements st join public.stores s on s.id=st.store_id where st.id=statement_id and s.owner_user_id=auth.uid()));
create policy notifications_self on public.notifications for select to authenticated using(user_id=auth.uid());
create policy notifications_self_update on public.notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy loyalty_self_read on public.loyalty_ledger for select to authenticated using(user_id=auth.uid());
create policy receipts_customer_read on public.receipts for select to authenticated using(uploaded_by=auth.uid());
create policy receipts_merchant_read on public.receipts for select to authenticated using(exists(select 1 from public.orders o join public.stores s on s.id=o.store_id where o.id=order_id and s.owner_user_id=auth.uid()));
create policy receipts_customer_insert on public.receipts for insert to authenticated with check(uploaded_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid() and o.payment_status='pending'));
create policy chat_threads_participant_read on public.chat_threads for select to authenticated using(customer_user_id=auth.uid() or assigned_staff_user_id=auth.uid());
create policy chat_threads_customer_insert on public.chat_threads for insert to authenticated with check(customer_user_id=auth.uid());
create policy chat_messages_participant_read on public.chat_messages for select to authenticated using(exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid())));
create policy chat_messages_participant_insert on public.chat_messages for insert to authenticated with check(sender_user_id=auth.uid() and sender_kind in ('customer','staff') and exists(select 1 from public.chat_threads t where t.id=thread_id and (t.customer_user_id=auth.uid() or t.assigned_staff_user_id=auth.uid()) and t.status<>'closed'));
create policy support_tickets_self_read on public.support_tickets for select to authenticated using(opened_by=auth.uid());
create policy support_tickets_self_insert on public.support_tickets for insert to authenticated with check(opened_by=auth.uid());
create policy disputes_self_read on public.disputes for select to authenticated using(opened_by=auth.uid());
create policy disputes_self_insert on public.disputes for insert to authenticated with check(opened_by=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.customer_user_id=auth.uid()));
create policy staff_permissions_self_read on public.staff_permissions for select to authenticated using(staff_user_id=auth.uid());
create policy owner_all_settings on public.settings for all to authenticated using(public.current_app_role()='owner') with check(public.current_app_role()='owner');
create policy owner_all_audit on public.audit_logs for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_accounts on public.ledger_accounts for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_journals on public.ledger_journals for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_finance_lines on public.ledger_lines for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_statements on public.statements for select to authenticated using(public.current_app_role()='owner');
create policy owner_all_payouts on public.payouts for select to authenticated using(public.current_app_role()='owner');

grant select on public.cities,public.stores,public.categories,public.products to anon,authenticated;
grant select on public.profiles,public.addresses,public.orders,public.order_items,public.order_events,
  public.courier_profiles,public.notifications,public.loyalty_ledger to authenticated;
grant insert on public.addresses,public.orders,public.order_events to authenticated;
grant update (display_name,preferred_language) on public.profiles to authenticated;

-- Owner policies for the remaining operational, finance and support tables.
do $$
declare t text;
begin
  foreach t in array array[
    'store_hours','store_payment_profiles','incidents','admin_alerts','categories','products','option_groups','options','courier_profiles','courier_devices','courier_locations','offers','ratings','receipts','fraud_events',
    'statement_payments','deposits','refunds','reconciliations','chat_threads','chat_messages','support_tickets','disputes','dispute_events','complaints',
    'promos','ad_campaigns','badges','push_subscriptions','jobs','files','ledger_accounts','ledger_journals','ledger_lines','statements','payouts'
  ] loop
    execute format('create policy owner_all on public.%I for all to authenticated using (public.current_app_role() = ''owner'') with check (public.current_app_role() = ''owner'')', t);
  end loop;
end; $$;

-- Explicit table grants are required on new Supabase projects with Data API auto-exposure disabled.
grant select,insert,update,delete on all tables in schema public to authenticated;
grant usage,select on all sequences in schema public to authenticated;
grant select on public.cities,public.stores,public.categories,public.products to anon;

-- All order writes must pass through private, validated transactional functions.
revoke insert,update,delete on public.orders,public.order_items,public.order_events from authenticated;
revoke insert on public.receipts from authenticated;
 
