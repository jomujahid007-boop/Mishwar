-- Local/demo seed only. All merchant and product rows are explicitly marked is_demo=true.
insert into public.cities(name_ar,name_en,slug,map_center_lat,map_center_lng) values
 ('الخرطوم','Khartoum','khartoum',15.5007,32.5599),
 ('أم درمان','Omdurman','omdurman',15.6445,32.4777),
 ('بحري','Bahri','bahri',15.6394,32.5341)
on conflict(slug) do nothing;

insert into public.categories(vertical,name_ar,name_en,sort_order)
select v.vertical,v.name_ar,v.name_en,v.sort_order from (values
 ('restaurant','مطاعم','Restaurants',1),
 ('pharmacy','صيدليات','Pharmacies',2),
 ('supermarket','سوبرماركت','Supermarkets',3)
) as v(vertical,name_ar,name_en,sort_order)
where not exists(select 1 from public.categories c where c.store_id is null and c.vertical=v.vertical and c.name_ar=v.name_ar);

insert into public.stores(city_id,vertical,name,slug,description,status,is_open,is_demo,minimum_order_sdg)
select c.id,v.vertical,v.name,v.slug,v.description,'approved',true,true,0
from public.cities c
cross join (values
 ('restaurant','مطعم تجريبي - النيل','demo-nile-restaurant','بيانات محلية للاختبار فقط'),
 ('pharmacy','صيدلية تجريبية - الشفاء','demo-shifa-pharmacy','بيانات محلية للاختبار فقط'),
 ('supermarket','سوبرماركت تجريبي - البركة','demo-baraka-market','بيانات محلية للاختبار فقط')
) as v(vertical,name,slug,description)
where c.slug='khartoum'
on conflict(slug) do nothing;

insert into public.products(store_id,name_ar,name_en,price_sdg,is_demo)
select id,'منتج اختبار','Demo product',10000,true
from public.stores where slug in ('demo-nile-restaurant','demo-shifa-pharmacy','demo-baraka-market')
and not exists(select 1 from public.products p where p.store_id=stores.id);

insert into public.ledger_accounts(code,name_ar,normal_balance) values
 ('STORE_RECEIVABLE','مستحقات المنشآت','debit'),
 ('COURIER_PAYABLE','مستحقات المندوبين','credit'),
 ('PLATFORM_BANK','حساب المنصة البنكي','debit'),
 ('PLATFORM_DELIVERY_SHARE','حصة المنصة من التوصيل','credit'),
 ('PLATFORM_FEES','رسوم المنصة','credit'),
 ('STORE_DEPOSITS','تأمينات المنشآت','credit'),
 ('REFUNDS_PAYABLE','مبالغ مستردة مستحقة','credit')
on conflict(code) do nothing;
