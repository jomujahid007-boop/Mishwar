-- Courier device binding: one approved device per courier; changes require an audited approval.
create table public.courier_device_requests (
  id uuid primary key default gen_random_uuid(),
  courier_user_id uuid not null references public.courier_profiles(user_id) on delete cascade,
  device_fingerprint_hash text not null check (device_fingerprint_hash ~ '^[0-9a-f]{64}$'),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  unique (courier_user_id, device_fingerprint_hash)
);
create index courier_device_requests_pending_idx
  on public.courier_device_requests(status, requested_at);

alter table public.courier_devices enable row level security;
alter table public.courier_device_requests enable row level security;

grant select on public.courier_devices, public.courier_device_requests to authenticated;

drop policy if exists courier_devices_self_read on public.courier_devices;
create policy courier_devices_self_read on public.courier_devices
for select to authenticated using (courier_user_id = auth.uid());
drop policy if exists courier_devices_owner_read on public.courier_devices;
create policy courier_devices_owner_read on public.courier_devices
for select to authenticated using (public.current_app_role() = 'owner');
drop policy if exists courier_devices_staff_read on public.courier_devices;
create policy courier_devices_staff_read on public.courier_devices
for select to authenticated using (
  public.current_app_role() = 'staff'
  and exists (
    select 1 from public.staff_permissions p
    where p.staff_user_id = auth.uid() and p.area = 'couriers' and (p.can_view or p.can_manage)
  )
  and exists (
    select 1 from public.courier_profiles cp
    where cp.user_id = courier_user_id
      and (
        not exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid())
        or exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid() and sc.city_id = cp.city_id)
      )
  )
);

drop policy if exists courier_device_requests_self_read on public.courier_device_requests;
create policy courier_device_requests_self_read on public.courier_device_requests
for select to authenticated using (courier_user_id = auth.uid());
drop policy if exists courier_device_requests_owner_all on public.courier_device_requests;
create policy courier_device_requests_owner_all on public.courier_device_requests
for all to authenticated using (public.current_app_role() = 'owner')
with check (public.current_app_role() = 'owner');
drop policy if exists courier_device_requests_staff_read on public.courier_device_requests;
create policy courier_device_requests_staff_read on public.courier_device_requests
for select to authenticated using (
  public.current_app_role() = 'staff'
  and exists (
    select 1 from public.staff_permissions p
    where p.staff_user_id = auth.uid() and p.area = 'couriers' and (p.can_view or p.can_manage)
  )
  and exists (
    select 1 from public.courier_profiles cp
    where cp.user_id = courier_user_id
      and (
        not exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid())
        or exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid() and sc.city_id = cp.city_id)
      )
  )
);

drop policy if exists courier_profiles_staff_read on public.courier_profiles;
create policy courier_profiles_staff_read on public.courier_profiles
for select to authenticated using (
  public.current_app_role() = 'staff'
  and exists (
    select 1 from public.staff_permissions p
    where p.staff_user_id = auth.uid() and p.area = 'couriers' and (p.can_view or p.can_manage)
  )
  and (
    not exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid())
    or exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid() and sc.city_id = courier_profiles.city_id)
  )
);
drop policy if exists profiles_staff_courier_read on public.profiles;
create policy profiles_staff_courier_read on public.profiles
for select to authenticated using (
  public.current_app_role() = 'staff'
  and exists (
    select 1 from public.staff_permissions p
    where p.staff_user_id = auth.uid() and p.area = 'couriers' and (p.can_view or p.can_manage)
  )
  and exists (
    select 1 from public.courier_profiles cp
    where cp.user_id = id
      and (
        not exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid())
        or exists (select 1 from public.staff_cities sc where sc.staff_user_id = auth.uid() and sc.city_id = cp.city_id)
      )
  )
);

create or replace function private.bind_courier_device(p_fingerprint_hash text)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
  v_device public.courier_devices;
  v_request public.courier_device_requests;
begin
  if v_actor is null or not exists (
    select 1 from public.profiles p
    join public.courier_profiles cp on cp.user_id = p.id
    where p.id = v_actor and p.role = 'courier' and p.status = 'active'
      and cp.approval_status = 'approved'
  ) then
    raise exception 'COURIER_NOT_ACTIVE';
  end if;
  if p_fingerprint_hash is null or p_fingerprint_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'INVALID_DEVICE_FINGERPRINT';
  end if;

  select * into v_device from public.courier_devices
  where courier_user_id = v_actor for update;
  if found and v_device.device_fingerprint_hash = p_fingerprint_hash and v_device.approved_at is not null then
    return jsonb_build_object('status','approved','requires_approval',false);
  end if;

  insert into public.courier_device_requests(courier_user_id,device_fingerprint_hash,status,requested_at)
  values(v_actor,p_fingerprint_hash,'pending',now())
  on conflict(courier_user_id,device_fingerprint_hash)
  do update set status='pending',requested_at=now(),reviewed_at=null,reviewed_by=null
  returning * into v_request;

  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_DEVICE_REQUESTED','courier_device_request',v_request.id::text,
    jsonb_build_object('status','pending'));

  return jsonb_build_object('status','pending','requires_approval',true,'request_id',v_request.id);
end;
$mishwar$;
revoke all on function private.bind_courier_device(text) from public, anon;
grant execute on function private.bind_courier_device(text) to authenticated;

create or replace function private.approve_courier_device(p_request_id uuid)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
  v_role text := coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_request public.courier_device_requests;
  v_city uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_role = 'owner' then
    perform private.require_owner_mfa();
  elsif v_role = 'staff' then
    if not exists (
      select 1 from public.staff_permissions p
      where p.staff_user_id = v_actor and p.area = 'couriers' and p.can_manage = true
    ) then raise exception 'DEVICE_APPROVAL_FORBIDDEN'; end if;
  else
    raise exception 'DEVICE_APPROVAL_FORBIDDEN';
  end if;

  select * into v_request from public.courier_device_requests
  where id = p_request_id and status = 'pending' for update;
  if not found then raise exception 'DEVICE_REQUEST_NOT_FOUND'; end if;

  select cp.city_id into v_city from public.courier_profiles cp
  where cp.user_id = v_request.courier_user_id and cp.approval_status = 'approved';
  if not found then raise exception 'COURIER_NOT_APPROVED'; end if;

  if v_role = 'staff'
     and exists (select 1 from public.staff_cities sc where sc.staff_user_id = v_actor)
     and not exists (select 1 from public.staff_cities sc where sc.staff_user_id = v_actor and sc.city_id = v_city)
  then raise exception 'STAFF_CITY_FORBIDDEN'; end if;

  insert into public.courier_devices(courier_user_id,device_fingerprint_hash,approved_at,approved_by)
  values(v_request.courier_user_id,v_request.device_fingerprint_hash,now(),v_actor)
  on conflict(courier_user_id) do update
    set device_fingerprint_hash=excluded.device_fingerprint_hash,
        approved_at=now(),approved_by=v_actor;

  update public.courier_device_requests
  set status='rejected',reviewed_at=now(),reviewed_by=v_actor
  where courier_user_id=v_request.courier_user_id and status='pending' and id<>v_request.id;
  update public.courier_device_requests
  set status='approved',reviewed_at=now(),reviewed_by=v_actor
  where id=v_request.id;

  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,'COURIER_DEVICE_APPROVED','courier_device_request',v_request.id::text,
    jsonb_build_object('courier_user_id',v_request.courier_user_id));

  return jsonb_build_object('status','approved','courier_user_id',v_request.courier_user_id);
end;
$mishwar$;
revoke all on function private.approve_courier_device(uuid) from public, anon;
grant execute on function private.approve_courier_device(uuid) to authenticated;

create or replace function public.bind_courier_device(p_fingerprint_hash text)
returns jsonb language sql security invoker
set search_path = public, private, pg_temp
as $mishwar$ select private.bind_courier_device(p_fingerprint_hash); $mishwar$;
revoke all on function public.bind_courier_device(text) from public, anon;
grant execute on function public.bind_courier_device(text) to authenticated;

create or replace function public.approve_courier_device(p_request_id uuid)
returns jsonb language sql security invoker
set search_path = public, private, pg_temp
as $mishwar$ select private.approve_courier_device(p_request_id); $mishwar$;
revoke all on function public.approve_courier_device(uuid) from public, anon;
grant execute on function public.approve_courier_device(uuid) to authenticated;

-- The owner MFA helper is intentionally callable so owner-only RPC wrappers can enforce AAL2.
grant execute on function private.require_owner_mfa() to authenticated;

create or replace function private.set_courier_online(p_online boolean)
returns boolean language plpgsql security definer
set search_path = pg_catalog, public, auth, private, pg_temp
as $mishwar$
declare v_actor uuid := auth.uid();
begin
  if v_actor is null or not exists (
    select 1 from public.profiles p
    where p.id=v_actor and p.role='courier' and p.status='active'
  ) then raise exception 'COURIER_NOT_ACTIVE'; end if;

  if p_online and not exists (
    select 1 from public.courier_profiles cp
    join public.courier_devices cd on cd.courier_user_id=cp.user_id
    where cp.user_id=v_actor and cp.approval_status='approved'
      and cp.city_id is not null and cp.last_location_at>=now()-interval '3 minutes'
      and cd.approved_at is not null
  ) then raise exception 'COURIER_DEVICE_OR_LOCATION_REQUIRED'; end if;

  update public.courier_profiles set is_online=p_online where user_id=v_actor;
  if not found then raise exception 'COURIER_PROFILE_NOT_FOUND'; end if;
  insert into public.audit_logs(actor_user_id,action,target_type,target_id,after_data)
  values(v_actor,case when p_online then 'COURIER_ONLINE' else 'COURIER_OFFLINE' end,
    'courier',v_actor::text,jsonb_build_object('is_online',p_online));
  return p_online;
end;
$mishwar$;
revoke all on function private.set_courier_online(boolean) from public, anon, authenticated;
grant execute on function private.set_courier_online(boolean) to authenticated;

create or replace function private.dispatch_next_courier(p_order_id uuid)
returns public.offers
language plpgsql security definer
set search_path=pg_catalog, public, auth, private, pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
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
  join public.courier_devices cd on cd.courier_user_id=cp.user_id and cd.approved_at is not null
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
  values(v_actor,'AUTO_DISPATCH_OFFER_CREATED','order',p_order_id::text,
    jsonb_build_object('offer_id',v_offer.id,'courier_user_id',v_courier));
  return v_offer;
end;
$mishwar$;
revoke all on function private.dispatch_next_courier(uuid) from public, anon, authenticated;
grant execute on function private.dispatch_next_courier(uuid) to authenticated;

-- Re-check staff city scope at the RPC boundary, not just in dashboard filtering.
create or replace function public.dispatch_next_courier(p_order_id uuid)
returns public.offers language plpgsql security invoker
set search_path=public,auth,private,pg_temp
as $mishwar$
declare
  v_actor uuid := auth.uid();
  v_role text := coalesce(auth.jwt()->'app_metadata'->>'role','customer');
  v_allowed boolean := false;
  v_order public.orders;
  v_offer public.offers;
begin
  if v_actor is null or not exists(
    select 1 from public.profiles p
    where p.id=v_actor and p.status='active' and p.role::text=v_role
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;

  if v_role='owner' then perform private.require_owner_mfa(); end if;
  select * into v_order from public.orders where id=p_order_id;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;

  select exists(
    select 1 from public.staff_permissions p
    where p.staff_user_id=v_actor and p.area='orders' and p.can_manage=true
  ) into v_allowed;
  if v_role<>'owner' and not (v_role='staff' and v_allowed) then raise exception 'DISPATCH_FORBIDDEN'; end if;

  if v_role='staff'
    and exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor)
    and not exists(select 1 from public.staff_cities sc where sc.staff_user_id=v_actor and sc.city_id=v_order.city_id)
  then raise exception 'STAFF_CITY_FORBIDDEN'; end if;

  v_offer:=private.dispatch_next_courier(p_order_id);
  return v_offer;
end;
$mishwar$;
revoke all on function public.dispatch_next_courier(uuid) from public, anon;
grant execute on function public.dispatch_next_courier(uuid) to authenticated;
