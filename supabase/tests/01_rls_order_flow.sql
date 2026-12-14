-- RLS, actor authorization, optimistic locking, payment gate and QR handover smoke test.
insert into auth.users(id,email,phone,raw_user_meta_data) values
 ('11111111-1111-4111-8111-111111111111','customer@mishwar.test','+249900000001','{"display_name":"عميل اختبار"}'),
 ('22222222-2222-4222-8222-222222222222','merchant@mishwar.test','+249900000002','{"display_name":"تاجر اختبار"}'),
 ('33333333-3333-4333-8333-333333333333','courier@mishwar.test','+249900000003','{"display_name":"مندوب اختبار"}'),
 ('44444444-4444-4444-8444-444444444444','owner@mishwar.test','+249900000004','{"display_name":"مالك اختبار"}')
on conflict(id) do nothing;

insert into auth.users(id,email,phone,raw_user_meta_data)
values('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','verified-customer@mishwar.test',null,'{"display_name":"Verified customer"}')
on conflict(id) do nothing;
do $$ begin
  if (select status from public.profiles where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>'pending' then raise exception 'UNVERIFIED_ACCOUNT_MUST_START_PENDING'; end if;
end $$;
update auth.users set email_confirmed_at=now() where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $$ begin
  if (select status from public.profiles where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>'active' then raise exception 'VERIFIED_EMAIL_MUST_ACTIVATE_CUSTOMER'; end if;
end $$;

update public.profiles set status='active' where id='11111111-1111-4111-8111-111111111111';
update public.profiles set role='merchant',status='active' where id='22222222-2222-4222-8222-222222222222';
update public.profiles set role='courier',status='active' where id='33333333-3333-4333-8333-333333333333';
update public.profiles set role='owner',status='active' where id='44444444-4444-4444-8444-444444444444';

insert into public.stores(id,owner_user_id,city_id,vertical,name,slug,status,is_open,is_demo,latitude,longitude)
select '55555555-5555-4555-8555-555555555555','22222222-2222-4222-8222-222222222222',id,'restaurant','مطعم اختبار حقيقي','qa-real-store','approved',true,false,15.5007,32.5599
from public.cities where slug='khartoum'
on conflict(id) do nothing;

insert into public.products(id,store_id,name_ar,name_en,price_sdg,is_demo)
values('88888888-8888-4888-8888-888888888888','55555555-5555-4555-8555-555555555555','وجبة اختبار','QA meal',10000,false)
on conflict(id) do nothing;
insert into public.addresses(id,user_id,label,address_text,latitude,longitude)
values('99999999-9999-4999-8999-999999999999','11111111-1111-4111-8111-111111111111','المنزل','عنوان اختبار - الخرطوم',15.5008,32.5600)
on conflict(id) do nothing;

insert into public.store_payment_profiles(store_id,bank_name,account_name,account_number,transfer_instructions,is_verified,verified_at)
values('55555555-5555-4555-8555-555555555555','بنك الاختبار','مطعم الاختبار','1234567890','حوّل المبلغ إلى حساب المنشأة',true,now())
on conflict(store_id) do nothing;

insert into public.courier_profiles(user_id,city_id,vehicle_type,vehicle_plate,approval_status,is_online)
select '33333333-3333-4333-8333-333333333333',id,'motorbike','QA-123','approved',false
from public.cities where slug='khartoum'
on conflict(user_id) do update set city_id=excluded.city_id,approval_status='approved',is_online=false;
insert into public.courier_locations(courier_user_id,latitude,longitude,accuracy_m,recorded_at)
values('33333333-3333-4333-8333-333333333333',15.5007,32.5599,8,now());

insert into public.orders(
 id,customer_user_id,store_id,courier_user_id,city_id,order_type,status,payment_status,
 items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,courier_percent,courier_share_sdg,
 platform_share_sdg,handover_code_hash,idempotency_key
)
select '66666666-6666-4666-8666-666666666666',
 '11111111-1111-4111-8111-111111111111','55555555-5555-4555-8555-555555555555',
 null,c.id,'store','PLACED','verified',
 50000,10000,0,60000,40,4000,6000,encode(digest('4321','sha256'),'hex'),'qa-order-1'
from public.cities c where c.slug='khartoum'
on conflict(id) do nothing;

insert into public.orders(
 id,customer_user_id,store_id,city_id,order_type,status,payment_status,
 items_subtotal_sdg,delivery_fee_sdg,total_sdg,courier_percent,courier_share_sdg,
 platform_share_sdg,idempotency_key
)
select '77777777-7777-4777-8777-777777777777',
 '11111111-1111-4111-8111-111111111111','55555555-5555-4555-8555-555555555555',
 c.id,'store','PLACED','pending',10000,10000,20000,40,4000,6000,'qa-order-pending'
from public.cities c where c.slug='khartoum'
on conflict(id) do nothing;

set role anon;
do $$ declare n integer; begin
  select count(*) into n from public.stores;
  if n <> 1 then raise exception 'RLS_PUBLIC_CATALOG_EXPECTED_1_GOT_%',n; end if;
end $$;
reset role;

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';
set request.jwt.claims = '{"sub":"11111111-1111-4111-8111-111111111111","app_metadata":{"role":"customer"}}';
do $$ declare n integer; changed integer; first_result jsonb; second_result jsonb; begin
  first_result := public.create_store_order(
    '55555555-5555-4555-8555-555555555555',
    '99999999-9999-4999-8999-999999999999',
    '[{"product_id":"88888888-8888-4888-8888-888888888888","quantity":2}]'::jsonb,
    500,
    'qa-create-order-0001'
  );
  if (first_result->>'total_sdg')::bigint <> 30500 then raise exception 'CHECKOUT_TOTAL_WRONG'; end if;
  if (first_result->>'courier_percent')::integer <> 40 or (first_result->>'courier_share_sdg')::bigint <> 4000 or (first_result->>'platform_share_sdg')::bigint <> 6000 then raise exception 'DELIVERY_SPLIT_MUST_BE_40_60_AT_3KM'; end if;
  if first_result->>'replayed' <> 'false' then raise exception 'FIRST_CHECKOUT_MUST_NOT_BE_REPLAY'; end if;
  second_result := public.create_store_order(
    '55555555-5555-4555-8555-555555555555',
    '99999999-9999-4999-8999-999999999999',
    '[{"product_id":"88888888-8888-4888-8888-888888888888","quantity":2}]'::jsonb,
    500,
    'qa-create-order-0001'
  );
  if first_result->>'order_id' <> second_result->>'order_id' then raise exception 'IDEMPOTENCY_CREATED_DUPLICATE_ORDER'; end if;
  if second_result->>'replayed' <> 'true' then raise exception 'SECOND_CHECKOUT_MUST_BE_REPLAY'; end if;
  select count(*) into n from public.orders;
  if n <> 3 then raise exception 'IDEMPOTENCY_ORDER_COUNT_WRONG_%',n; end if;
  select count(*) into n from public.orders;
  if n <> 3 then raise exception 'RLS_CUSTOMER_ORDERS_EXPECTED_3_GOT_%',n; end if;
  begin
    update public.orders set status='DELIVERED' where id='66666666-6666-4666-8666-666666666666';
    get diagnostics changed = row_count;
    if changed <> 0 then raise exception 'DIRECT_ORDER_STATUS_UPDATE_MUST_BE_BLOCKED'; end if;
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.transition_order('66666666-6666-4666-8666-666666666666','PLACED','ACCEPTED',null);
    raise exception 'EXPECTED_CUSTOMER_TRANSITION_DENIAL';
  exception when others then
    if sqlerrm <> 'ORDER_TRANSITION_FORBIDDEN' then raise; end if;
  end;
end $$;

-- Customer receipt upload is private, duplicate evidence is flagged, and the merchant verifies payment.
do $$ declare
  v_order uuid;
  v_receipt jsonb;
  v_duplicate jsonb;
  v_receipt_id uuid;
  v_hash text := encode(digest('mishwar-qa-receipt-bytes','sha256'),'hex');
  v_path text;
  v_i integer;
begin
  select id into v_order from public.orders where idempotency_key='qa-create-order-0001';
  v_path := auth.uid()::text||'/'||v_order::text||'/receipt-original.jpg';
  insert into storage.objects(id,bucket_id,name,owner)
  values('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1','mishwar-private',v_path,auth.uid());
  v_receipt := public.register_receipt(v_order,v_path,v_hash,'QA-TRANSFER-001',30500);
  if v_receipt->>'accepted'<>'true' then raise exception 'RECEIPT_NOT_ACCEPTED'; end if;
  v_receipt_id := (v_receipt->>'receipt_id')::uuid;

  for v_i in 1..3 loop
    v_path := auth.uid()::text||'/'||v_order::text||'/receipt-duplicate-'||v_i||'.jpg';
    insert into storage.objects(id,bucket_id,name,owner)
    values(gen_random_uuid(),'mishwar-private',v_path,auth.uid());
    v_duplicate := public.register_receipt(v_order,v_path,v_hash,'QA-TRANSFER-DUP-'||v_i,30500);
    if v_duplicate->>'accepted'<>'false' or v_duplicate->>'reason'<>'DUPLICATE_RECEIPT' then
      raise exception 'DUPLICATE_RECEIPT_NOT_FLAGGED';
    end if;
  end loop;
  if (select status from public.profiles where id=auth.uid())<>'blocked' then
    raise exception 'THREE_FRAUD_STRIKES_MUST_BLOCK_ACCOUNT';
  end if;
end $$;

set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';
set request.jwt.claims = '{"sub":"22222222-2222-4222-8222-222222222222","app_metadata":{"role":"merchant"}}';
do $$ declare v_order_id uuid; v_receipt_id uuid; v_payment public.payment_status; begin
  select id into v_order_id from public.orders where idempotency_key='qa-create-order-0001';
  select id into v_receipt_id from public.receipts where transaction_reference='QA-TRANSFER-001';
  perform public.verify_order_payment(v_order_id,v_receipt_id,'verified','Bank transfer checked');
  select payment_status into v_payment from public.orders where id=v_order_id;
  if v_payment<>'verified' then raise exception 'MERCHANT_PAYMENT_VERIFICATION_FAILED'; end if;
end $$;

select public.transition_order('66666666-6666-4666-8666-666666666666','PLACED','ACCEPTED','receipt verified');
select public.transition_order('66666666-6666-4666-8666-666666666666','ACCEPTED','PREPARING',null);
select private.transition_order('66666666-6666-4666-8666-666666666666','PREPARING','READY',null);
do $$ begin
  begin
    perform public.transition_order('77777777-7777-4777-8777-777777777777','PLACED','ACCEPTED',null);
    raise exception 'EXPECTED_PAYMENT_GATE';
  exception when others then
    if sqlerrm <> 'PAYMENT_NOT_VERIFIED' then raise; end if;
  end;
end $$;

set request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
set request.jwt.claims = '{"sub":"33333333-3333-4333-8333-333333333333","app_metadata":{"role":"courier"}}';
select public.bind_courier_device(encode(digest('mishwar-qa-device-1','sha256'),'hex'));

set request.jwt.claim.sub = '44444444-4444-4444-8444-444444444444';
set request.jwt.claims = '{"sub":"44444444-4444-4444-8444-444444444444","app_metadata":{"role":"owner"},"aal":"aal1"}';
do $$ begin
  begin
    perform public.dispatch_next_courier('66666666-6666-4666-8666-666666666666');
    raise exception 'EXPECTED_OWNER_MFA_GATE';
  exception when others then
    if sqlerrm<>'OWNER_MFA_REQUIRED' then raise; end if;
  end;
end $$;
set request.jwt.claims = '{"sub":"44444444-4444-4444-8444-444444444444","app_metadata":{"role":"owner"},"aal":"aal2"}';
select public.approve_courier_device((select id from public.courier_device_requests where courier_user_id='33333333-3333-4333-8333-333333333333' and status='pending'));

set request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
set request.jwt.claims = '{"sub":"33333333-3333-4333-8333-333333333333","app_metadata":{"role":"courier"}}';
select public.set_courier_online(true);

set request.jwt.claim.sub = '44444444-4444-4444-8444-444444444444';
set request.jwt.claims = '{"sub":"44444444-4444-4444-8444-444444444444","app_metadata":{"role":"owner"},"aal":"aal2"}';
do $mishwar$ declare v_offer public.offers; begin
  v_offer := public.dispatch_next_courier('66666666-6666-4666-8666-666666666666');
  if v_offer.status<>'offered' then raise exception 'DISPATCH_OFFER_NOT_CREATED'; end if;
end $mishwar$;

set request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
set request.jwt.claims = '{"sub":"33333333-3333-4333-8333-333333333333","app_metadata":{"role":"courier"}}';
do $mishwar$ declare v_offer uuid; v_result jsonb; begin
  select id into v_offer from public.offers where order_id='66666666-6666-4666-8666-666666666666' and courier_user_id=auth.uid();
  v_result := public.respond_to_offer(v_offer,'accepted');
  if v_result->>'accepted'<>'true' then raise exception 'DISPATCH_OFFER_NOT_ACCEPTED'; end if;
end $mishwar$;
select private.transition_order('66666666-6666-4666-8666-666666666666','ASSIGNED','PICKED_UP',null);
select private.transition_order('66666666-6666-4666-8666-666666666666','PICKED_UP','ON_THE_WAY',null);
do $$ declare ok boolean; begin
  ok := public.verify_order_handover('66666666-6666-4666-8666-666666666666','0000');
  if ok then raise exception 'WRONG_HANDOVER_CODE_ACCEPTED'; end if;
  select public.verify_order_handover('66666666-6666-4666-8666-666666666666','4321') into ok;
  if not ok then raise exception 'VALID_HANDOVER_CODE_REJECTED'; end if;
end $$;
select private.transition_order('66666666-6666-4666-8666-666666666666','ON_THE_WAY','DELIVERED',null);
select public.record_courier_emergency('QA incident after delivery',null,15.5007,32.5599);

reset role;

-- Balanced journal commits; an unbalanced journal is rejected by deferred constraints.
with journal as (
  insert into public.ledger_journals(event_type,reference_id,description,created_by)
  values('qa_test','balanced-1','Balanced test journal','44444444-4444-4444-8444-444444444444')
  returning id
)
insert into public.ledger_lines(journal_id,account_code,debit_sdg,credit_sdg)
select id,'PLATFORM_BANK',1000,0 from journal
union all
select id,'PLATFORM_FEES',0,1000 from journal;

do $$ declare v_journal uuid; begin
  begin
    insert into public.ledger_journals(event_type,reference_id,description,created_by)
    values('qa_test','unbalanced-1','Unbalanced test journal','44444444-4444-4444-8444-444444444444')
    returning id into v_journal;
    insert into public.ledger_lines(journal_id,account_code,debit_sdg,credit_sdg)
    values(v_journal,'PLATFORM_BANK',500,0);
    set constraints all immediate;
    raise exception 'EXPECTED_LEDGER_BALANCE_FAILURE';
  exception when others then
    if sqlerrm <> 'LEDGER_JOURNAL_UNBALANCED' then raise; end if;
  end;
end $$;

do $$ declare n integer; status_value public.order_status; attempts integer; begin
  select status into status_value from public.orders where id='66666666-6666-4666-8666-666666666666';
  if status_value <> 'DELIVERED' then raise exception 'ORDER_FLOW_DID_NOT_COMPLETE'; end if;
  select count(*) into n from public.order_events where order_id='66666666-6666-4666-8666-666666666666';
  if n <> 8 then raise exception 'EXPECTED_8_ORDER_EVENTS_GOT_%',n; end if;
  select handover_attempts into attempts from public.orders where id='66666666-6666-4666-8666-666666666666';
  if attempts <> 1 then raise exception 'HANDOVER_ATTEMPT_COUNTER_WRONG'; end if;
  select count(*) into n from public.ledger_journals where event_type='ORDER_DELIVERED' and reference_id='66666666-6666-4666-8666-666666666666';
  if n<>1 then raise exception 'DELIVERY_LEDGER_JOURNAL_MISSING'; end if;
  if (select sum(debit_sdg) from public.ledger_lines l join public.ledger_journals j on j.id=l.journal_id where j.event_type='ORDER_DELIVERED' and j.reference_id='66666666-6666-4666-8666-666666666666') <> 10000 then raise exception 'DELIVERY_LEDGER_DEBIT_WRONG'; end if;
  if (select sum(credit_sdg) from public.ledger_lines l join public.ledger_journals j on j.id=l.journal_id where j.event_type='ORDER_DELIVERED' and j.reference_id='66666666-6666-4666-8666-666666666666') <> 10000 then raise exception 'DELIVERY_LEDGER_CREDIT_WRONG'; end if;
end $$;
