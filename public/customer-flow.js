const sessionKey = "mishwar-session";
const lastOrderKey = "mishwar-last-order";
const state = {
  session: readJson(localStorage.getItem(sessionKey)), profile: null, profilePromise: null,
  store: null, products: [], storeSlug: "", storeLoading: false, storeLoaded: false,
  cart: readJson(localStorage.getItem("mishwar-cart")) || { storeId: null, storeName: "", items: [] }, addresses: [], addressesLoaded: false, addressesAttempted: false,
  orders: [], ordersLoaded: false, ordersAttempted: false, order: null, orderId: "", orderLoading: false, orderLoaded: false,
  notice: "", busy: false, roleCheck: "", merchantStores: [], merchantOrders: [], merchantAttempted: false, paymentProfile: null,
  courierProfile: null, courierOffers: [], courierEarnings: null, courierAttempted: false, courierDeviceStatus: "unknown",
  adminOverview: null, adminCouriers: [], adminReadyOrders: [], adminIncidents: [], adminPaymentProfiles: [], adminAlerts: [], adminDeviceRequests: [], adminAttempted: false,
  mfaFactors: [], mfaEnroll: null, mfaFactorId: "", mfaChallengeId: "", mfaError: "", mfaAal: null, mfaLoaded: false
};
function readJson(value) { try { return value ? JSON.parse(value) : null; } catch { return null; } }
function uuid() { if (crypto.randomUUID) return crypto.randomUUID(); const b=new Uint8Array(16); crypto.getRandomValues(b); b[6]=(b[6]&15)|64; b[8]=(b[8]&63)|128; const h=Array.from(b,x=>x.toString(16).padStart(2,"0")).join(""); return h.slice(0,8)+"-"+h.slice(8,12)+"-"+h.slice(12,16)+"-"+h.slice(16,20)+"-"+h.slice(20); }
function cfg() { return window.MISHWAR_CONFIG || {}; }
function base() { const c=cfg(); return c.supabaseUrl && c.publishableKey ? c.supabaseUrl.replace(/\/$/,"") : ""; }
function esc(value) { return String(value ?? "").replace(/[&<>"']/g, c => ({ "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c])); }
function money(value) { return new Intl.NumberFormat("ar-SD").format(Number(value || 0)) + " ج.س"; }
function currentAal() { try { const part=state.session?.access_token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/"); return JSON.parse(atob(part)).aal||"aal1"; } catch { return "aal1"; } }
function saveSession(session) { state.session=session; localStorage.setItem(sessionKey,JSON.stringify(session)); state.profile=null; }
function clearSession() { state.session=null; state.profile=null; localStorage.removeItem(sessionKey); }
function headers(extra) {
  const h = new Headers(extra || {});
  h.set("apikey",cfg().publishableKey || "");
  if (state.session?.access_token) h.set("Authorization","Bearer "+state.session.access_token);
  return h;
}
async function refresh() {
  if (!state.session?.refresh_token || !base()) return false;
  const response=await fetch(base()+"/auth/v1/token?grant_type=refresh_token",{
    method:"POST",headers:{"apikey":cfg().publishableKey,"Content-Type":"application/json"},
    body:JSON.stringify({refresh_token:state.session.refresh_token})
  });
  if (!response.ok) { clearSession(); return false; }
  saveSession(await response.json()); return true;
}
async function api(path,options) {
  if (!base()) throw new Error("BACKEND_NOT_CONFIGURED");
  const opts=options||{}, h=headers(opts.headers);
  let body=opts.body;
  if (body && !(body instanceof FormData) && typeof body!=="string") {
    h.set("Content-Type","application/json"); body=JSON.stringify(body);
  }
  let response=await fetch(base()+"/functions/v1/mishwar-api"+path,{...opts,headers:h,body});
  if (response.status===401 && state.session?.refresh_token && await refresh()) {
    const retryHeaders=headers(opts.headers);
    if (body && !(body instanceof FormData) && typeof body!=="string") retryHeaders.set("Content-Type","application/json");
    response=await fetch(base()+"/functions/v1/mishwar-api"+path,{...opts,headers:retryHeaders,body});
  }
  const data=await response.json().catch(()=>({error:"INVALID_SERVER_RESPONSE"}));
  if (!response.ok) throw new Error(data.error || "REQUEST_FAILED");
  return data;
}
async function authRequest(path,body) {
  if (!base()) throw new Error("BACKEND_NOT_CONFIGURED");
  const response=await fetch(base()+"/auth/v1/"+path,{
    method:"POST",headers:{"apikey":cfg().publishableKey,"Content-Type":"application/json"},body:JSON.stringify(body)
  });
  const data=await response.json().catch(()=>({}));
  if (!response.ok) throw new Error(data.msg || data.message || data.error_description || data.error || "AUTH_FAILED");
  return data;
}
async function profile() {
  if (state.profile) return state.profile;
  if (!state.session) return null;
  if (!state.profilePromise) state.profilePromise=api("/me").then(r=>{state.profile=r.profile;return state.profile;}).finally(()=>{state.profilePromise=null;});
  return state.profilePromise;
}
function statusMessage(error) {
  const map={
    BACKEND_NOT_CONFIGURED:"الخدمات الخلفية لم تُربط بعد.", AUTH_REQUIRED:"سجّل الدخول أولاً.", OWNER_MFA_REQUIRED:"يجب إكمال المصادقة الثنائية لمالك المنصة قبل تنفيذ هذا الإجراء.", COURIER_DEVICE_CHANGE_PENDING:"هذا الجهاز غير معتمد. أرسل طلب تغيير الجهاز وانتظر موافقة الإدارة.",
    INVALID_SESSION:"انتهت جلسة الدخول. سجّل الدخول من جديد.", ACCOUNT_NOT_ACTIVE:"حسابك بانتظار اكتمال التحقق والموافقة.",
    STORE_NOT_AVAILABLE:"المنشأة غير متاحة حالياً.", STORE_PAYMENT_DETAILS_MISSING:"المنشأة لم تعتمد بيانات التحويل البنكي بعد.",
    ADDRESS_NOT_FOUND:"عنوان التوصيل غير موجود في حسابك.", PRODUCT_NOT_AVAILABLE:"أحد المنتجات لم يعد متاحاً.",
    MINIMUM_ORDER_NOT_MET:"قيمة السلة أقل من الحد الأدنى للطلب.", MAX_DELIVERY_DISTANCE_EXCEEDED:"عنوان التوصيل خارج نطاق هذه المنشأة.",
    DUPLICATE_RECEIPT:"تم رصد إيصال أو رقم تحويل مكرر. تمت إحالة العملية للمراجعة.",
    RECEIPT_AMOUNT_MISMATCH:"قيمة الإيصال لا تطابق إجمالي الطلب.", ORDER_NOT_AWAITING_PAYMENT:"هذا الطلب لا ينتظر إثبات دفع حالياً."
  };
  return map[error?.message] || "تعذر إكمال العملية. راجع البيانات وحاول مرة أخرى.";
}
function notice(text) { state.notice=text; }
function noticeHtml() { return state.notice ? '<div class="notice" id="flow-notice">'+esc(state.notice)+'</div>' : ""; }
function field(label,name,placeholder,type,required) {
  return '<label class="flow-field"><span>'+esc(label)+'</span><input name="'+esc(name)+'" type="'+(type||"text")+'" placeholder="'+esc(placeholder||"")+'"'+(type==="number"?' step="any"':'')+(required===false?'':' required')+' /></label>';
}
function button(label,action,disabled) {
  return '<button class="btn" type="button" data-flow-action="'+action+'" '+(disabled?"disabled":"")+'>'+esc(label)+'</button>';
}
function loginPage() {
  const next=new URLSearchParams(location.search).get("next") || "/customer";
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · تسجيل الدخول</div><h1>مرحباً بعودتك</h1><p class="sub">ادخل رقم الهاتف أو البريد وكلمة المرور.</p>'+noticeHtml()+
    '<form id="flow-login-form" data-next="'+esc(next)+'">'+field("رقم الهاتف أو البريد الإلكتروني","identifier","+249… أو name@example.com")+
    field("كلمة المرور","password","كلمة المرور","password")+
    '<button class="btn" type="submit" '+(state.busy?"disabled":"")+'>دخول</button></form>'+
    '<p class="sub" style="margin-top:16px">ليس لديك حساب؟ <a class="nav-item" href="/register">إنشاء حساب عميل</a></p></section>';
}
function registerPage() {
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · حساب جديد</div><h1>أنشئ حساب العميل</h1><p class="sub">التسجيل لا يفعّل الطلبات قبل اكتمال التحقق من الحساب.</p>'+noticeHtml()+
    '<form id="flow-register-form">'+field("الاسم","display_name","الاسم الكامل")+
    field("رقم الهاتف أو البريد الإلكتروني","identifier","+249… أو name@example.com")+
    field("كلمة المرور","password","8 أحرف على الأقل","password")+
    '<button class="btn" type="submit" '+(state.busy?"disabled":"")+'>إنشاء الحساب</button></form>'+
    '<p class="sub" style="margin-top:16px">لديك حساب؟ <a class="nav-item" href="/login">تسجيل الدخول</a></p></section>';
}
function storePage() {
  if (state.storeLoading) return '<section class="panel"><div class="empty-state">جاري تحميل قائمة المنشأة…</div></section>';
  if (!state.store) return '<section class="panel"><div class="empty-state">لم يتم العثور على المنشأة أو أنها غير متاحة.</div>'+button("إعادة المحاولة","reload-store")+'</section>';
  const products=state.products.map(p=>{
    const blocked=!!p.requires_prescription;
    return '<article class="store-card"><div class="store-art">'+(blocked?"💊":"🛍️")+'</div><div class="store-info"><strong>'+esc(p.name_ar)+'</strong><p>'+esc(p.description||"")+'</p><div class="store-meta"><span>'+money(p.price_sdg)+'</span><span class="store-tag">'+(blocked?"وصفة مطلوبة":"متاح")+'</span></div>'+
      (blocked?'<small>الطلب متوقف حتى تفعيل التحقق من الوصفات الطبية.</small>':'<button class="btn" type="button" data-flow-action="add-product" data-product-id="'+esc(p.id)+'">أضف للسلة</button>')+
      '</div></article>';
  }).join("");
  return '<section class="panel"><div class="eyebrow">MISHWAR · '+esc(state.store.vertical)+'</div><h1>'+esc(state.store.name)+'</h1><p class="sub">'+esc(state.store.description||state.store.address_text||"")+'</p>'+
    '<div class="store-meta"><span>'+(state.store.is_verified?"✓ منشأة موثقة":"منشأة معتمدة")+'</span><span>الحد الأدنى '+money(state.store.minimum_order_sdg)+'</span></div>'+
    '<div class="section-title"><h2>قائمة المنتجات</h2><small>الأسعار من قاعدة البيانات</small></div><div class="store-grid">'+(products||'<div class="empty-state">لا توجد منتجات متاحة حالياً.</div>')+'</div>'+
    '<div class="section-title"><h2>سلتك</h2><small>'+state.cart.items.reduce((n,x)=>n+x.quantity,0)+' منتج</small></div>'+button("عرض السلة","open-cart")+'</section>'+noticeHtml();
}
function cartPage() {
  if (!state.cart.items.length) return '<section class="panel flow-panel"><h1>سلة مشترياتك</h1><div class="empty-state">السلة فارغة حالياً.</div><a class="btn" href="/customer">تصفح المنشآت</a></section>';
  const lines=state.cart.items.map(item=>'<div class="line"><div><strong>'+esc(item.name_ar)+'</strong><small>'+money(item.price_sdg)+'</small></div><div class="qty"><button type="button" data-flow-action="qty-minus" data-product-id="'+esc(item.id)+'">−</button><b>'+item.quantity+'</b><button type="button" data-flow-action="qty-plus" data-product-id="'+esc(item.id)+'">+</button></div><b>'+money(item.price_sdg*item.quantity)+'</b></div>').join("");
  const addresses=state.addresses.map(a=>'<option value="'+esc(a.id)+'">'+esc(a.label)+' — '+esc(a.address_text)+'</option>').join("");
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · السلة</div><h1>'+esc(state.cart.storeName)+'</h1>'+noticeHtml()+lines+
    '<div class="line"><b>الإجمالي التقديري للمنتجات</b><strong>'+money(state.cart.items.reduce((n,x)=>n+x.price_sdg*x.quantity,0))+'</strong></div>'+
    '<label class="flow-field"><span>عنوان التوصيل</span><select id="flow-address"><option value="">اختر عنواناً محفوظاً</option>'+addresses+'</select></label>'+
    '<a class="nav-item" href="/customer/addresses">إدارة العناوين</a>'+
    '<label class="flow-field"><span>إكرامية المندوب (اختياري)</span><input id="flow-tip" type="number" min="0" step="1" value="0" /></label>'+
    '<p class="sub">سيتم حساب مسافة الطريق ورسوم التوصيل وتقسيمها من الخادم عند تأكيد الطلب.</p>'+
    button("تأكيد الطلب","checkout",state.busy)+'</section>';
}
function addressesPage() {
  const rows=state.addresses.map(a=>'<div class="line"><div><strong>'+esc(a.label)+'</strong><small>'+esc(a.address_text)+'</small></div><span class="pill">محفوظ</span></div>').join("");
  return '<section class="panel flow-panel"><h1>عناويني</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد عناوين محفوظة.</div>')+
    '<div class="section-title"><h2>إضافة عنوان</h2><small>أدخل إحداثيات موقعك بدقة</small></div>'+
    '<form id="flow-address-form">'+field("اسم العنوان","label","المنزل / العمل")+
    field("وصف العنوان","address_text","الحي والشارع والعلامة المميزة")+
    field("خط العرض Latitude","latitude","15.5007","number")+
    field("خط الطول Longitude","longitude","32.5599","number")+
    field("المبنى (اختياري)","building","رقم المبنى","text",false)+
    field("ملاحظات (اختياري)","notes","تعليمات للمندوب","text",false)+
    '<button class="btn" type="submit">حفظ العنوان</button></form>'+
    '<p class="sub">خريطة تحديد الموقع ستضاف بعد اختيار مزود خرائط مجاني مناسب. لا نستخدم إحداثيات تقديرية.</p></section>';
}
function ordersPage() {
  const rows=state.orders.map(o=>'<a class="line nav-item" href="/customer/order/'+esc(o.id)+'"><div><strong>طلب #'+esc(o.order_number)+'</strong><small>'+esc(o.status)+' · '+new Date(o.created_at).toLocaleString("ar")+'</small></div><b>'+money(o.total_sdg)+'</b></a>').join("");
  return '<section class="panel flow-panel"><h1>طلباتي</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد طلبات حتى الآن.</div>')+'</section>';
}
function orderPage() {
  if (state.orderLoading) return '<section class="panel"><div class="empty-state">جاري تحميل الطلب…</div></section>';
  const o=state.order;
  if (!o) return '<section class="panel"><div class="empty-state">تعذر العثور على الطلب.</div></section>';
  const pay=o.payment_details_snapshot||{};
  const receipts=(o.receipts||[]).map(r=>'<div class="line"><span>إيصال '+esc(r.transaction_reference)+'</span><span class="pill">'+esc(r.verification_status)+'</span></div>').join("");
  const last=readJson(localStorage.getItem(lastOrderKey));
  const handover=last&&last.order_id===o.id&&last.handover_code?'<div class="notice"><strong>رمز التسليم الخاص بك: '+esc(last.handover_code)+'</strong><br>اعرض رمز QR أو الرمز للمندوب عند استلام الطلب.</div>':"";
  const receiptForm=o.payment_status==="pending"?'<form id="flow-receipt-form" data-order-id="'+esc(o.id)+'"><h3>إثبات التحويل</h3>'+field("رقم مرجع التحويل","transaction_reference","رقم العملية")+
    field("المبلغ المدفوع بالجنيه","amount_sdg",String(o.total_sdg),"number")+
    '<label class="flow-field"><span>صورة الإيصال أو PDF</span><input name="file" type="file" accept="image/jpeg,image/png,image/webp,application/pdf" required /></label>'+
    '<button class="btn" type="submit">إرسال الإيصال للمراجعة</button></form>':"";
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · متابعة الطلب</div><h1>طلب #'+esc(o.order_number)+'</h1>'+noticeHtml()+
    '<div class="line"><span>الحالة</span><b>'+esc(o.status)+'</b></div><div class="line"><span>حالة الدفع</span><b>'+esc(o.payment_status)+'</b></div>'+
    (pay.bank_name?'<div class="notice"><strong>بيانات التحويل للمنشأة</strong><br>البنك: '+esc(pay.bank_name)+'<br>اسم الحساب: '+esc(pay.account_name)+'<br>رقم الحساب: '+esc(pay.account_number)+'<br>'+esc(pay.instructions||"")+'</div>':"")+
    '<div class="line"><span>إجمالي المنتجات</span><b>'+money(o.items_subtotal_sdg)+'</b></div><div class="line"><span>التوصيل</span><b>'+money(o.delivery_fee_sdg)+'</b></div><div class="line"><span>الإجمالي</span><b>'+money(o.total_sdg)+'</b></div>'+
    handover+receipts+receiptForm+'</section>';
}
function accountPage() {
  const p=state.profile;
  if (!p) return '<section class="panel flow-panel"><div class="empty-state">سجّل الدخول لعرض حسابك.</div><a class="btn" href="/login">تسجيل الدخول</a></section>';
  return '<section class="panel flow-panel"><h1>حسابي</h1>'+noticeHtml()+'<div class="line"><span>الاسم</span><b>'+esc(p.display_name)+'</b></div><div class="line"><span>رقم الهاتف</span><b>'+esc(p.phone_e164||"—")+'</b></div><div class="line"><span>حالة الحساب</span><b>'+esc(p.status)+'</b></div>'+button("تسجيل الخروج","logout")+'</section>';
}
function merchantPage() {
  const store=state.merchantStores[0];
  const orders=state.merchantOrders.map(o=>{
    const items=(o.order_items||[]).map(x=>'<div class="line"><span>'+esc(x.product_name_snapshot)+' × '+x.quantity+'</span><b>'+money(x.line_total_sdg)+'</b></div>').join("");
    const receipts=(o.receipts||[]).map(r=>{
      const actions=r.verification_status==="pending"
        ? '<div><button class="btn" type="button" data-flow-action="verify-payment" data-order-id="'+esc(o.id)+'" data-receipt-id="'+esc(r.id)+'">اعتماد الدفع</button> <button class="btn" type="button" data-flow-action="reject-payment" data-order-id="'+esc(o.id)+'" data-receipt-id="'+esc(r.id)+'">رفض الإيصال</button></div>'
        : "";
      return '<div class="line"><div><strong>'+esc(r.transaction_reference)+'</strong><small>'+money(r.amount_sdg)+' · '+esc(r.verification_status)+'</small>'+(r.preview_url?'<a href="'+esc(r.preview_url)+'" target="_blank" rel="noopener noreferrer">عرض الإيصال</a>':"")+'</div>'+actions+'</div>';
    }).join("");
    let transition="";
    if(o.status==="PLACED"&&o.payment_status==="verified")transition=button("قبول الطلب","order-accept").replace('data-flow-action="order-accept"','data-flow-action="order-accept" data-order-id="'+esc(o.id)+'"');
    else if(o.status==="ACCEPTED")transition=button("بدء التحضير","order-prepare").replace('data-flow-action="order-prepare"','data-flow-action="order-prepare" data-order-id="'+esc(o.id)+'"');
    else if(o.status==="PREPARING")transition=button("جاهز للاستلام","order-ready").replace('data-flow-action="order-ready"','data-flow-action="order-ready" data-order-id="'+esc(o.id)+'"');
    return '<article class="panel"><div class="line"><strong>طلب #'+esc(o.order_number)+'</strong><span class="pill">'+esc(o.status)+'</span></div><div class="line"><span>الدفع</span><b>'+esc(o.payment_status)+'</b></div><div class="line"><span>الإجمالي</span><b>'+money(o.total_sdg)+'</b></div>'+items+receipts+transition+'</article>';
  }).join("");
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · المنشآت</div><h1>إدارة الطلبات</h1>'+noticeHtml()+button("تحديث الطلبات","refresh-merchant")+
    (store?'<div class="line"><strong>'+esc(store.name)+'</strong><span class="pill">'+esc(store.status)+'</span></div>':'<div class="empty-state">لا توجد منشأة مرتبطة بهذا الحساب بعد.</div>')+
    '<div class="section-title"><h2>الطلبات الواردة</h2><small>'+state.merchantOrders.length+' طلب</small></div>'+
    (orders||'<div class="empty-state">لا توجد طلبات حالياً.</div>')+'</section>';
}
function merchantSettingsPage() {
  const store=state.merchantStores[0], p=state.paymentProfile;
  if(!store)return '<section class="panel flow-panel"><h1>بيانات المنشأة</h1><div class="empty-state">لا توجد منشأة مرتبطة بهذا الحساب.</div></section>';
  return '<section class="panel flow-panel"><h1>بيانات التحويل البنكي</h1><p class="sub">هذه البيانات تظهر للعميل عند إنشاء الطلب بعد اعتماد الإدارة لها.</p>'+noticeHtml()+
    '<div class="line"><span>حالة الاعتماد</span><b>'+(p&&p.is_verified?'معتمد':'بانتظار اعتماد الإدارة')+'</b></div>'+
    '<form id="flow-payment-profile-form" data-store-id="'+esc(store.id)+'">'+
    field("اسم البنك","bank_name",p?.bank_name||"")+
    field("اسم صاحب الحساب","account_name",p?.account_name||"")+
    field("رقم الحساب / الآيبان","account_number",p?.account_number||"")+
    field("تعليمات التحويل","transfer_instructions",p?.transfer_instructions||"","text",false)+
    '<button class="btn" type="submit">حفظ بيانات التحويل</button></form>'+
    '<p class="sub">تعديل بيانات الحساب يلغي الاعتماد السابق تلقائياً حتى تراجع الإدارة البيانات الجديدة.</p></section>';
}
async function loadMerchantData(rerender) {
  if(state.merchantAttempted)return;
  state.merchantAttempted=true;
  try {
    const results=await Promise.all([api("/merchant/stores"),api("/merchant/orders")]);
    state.merchantStores=results[0].stores||[];
    state.merchantOrders=results[1].orders||[];
    if(state.merchantStores.length){
      const p=await api("/merchant/stores/"+encodeURIComponent(state.merchantStores[0].id)+"/payment-profile");
      state.paymentProfile=p.payment_profile;
    }
  } catch(e) { notice(statusMessage(e)); }
  rerender();
}
function courierPage() {
  const p=state.courierProfile;
  const offers=state.courierOffers.map(o=>{
    const order=Array.isArray(o.orders)?o.orders[0]:o.orders;
    const address=order?.delivery_address_snapshot||{};
    return '<article class="panel"><div class="line"><strong>عرض توصيل #'+esc(order?.order_number||o.order_id)+'</strong><span class="pill">متاح</span></div>'+
      '<div class="line"><span>المنشأة</span><b>'+esc(order?.store_name_snapshot||"—")+'</b></div>'+
      '<div class="line"><span>العنوان</span><b>'+esc(address.address_text||"—")+'</b></div>'+
      '<div class="line"><span>رسوم التوصيل</span><b>'+money(order?.delivery_fee_sdg)+'</b></div>'+
      '<div class="line"><span>المسافة</span><b>'+esc(order?.distance_km||"—")+' كم</b></div>'+
      '<small>ينتهي العرض: '+new Date(o.expires_at).toLocaleTimeString("ar")+'</small>'+
      '<div class="flow-actions"><button class="btn" type="button" data-flow-action="offer-accept" data-offer-id="'+esc(o.id)+'">قبول التوصيل</button> <button class="btn" type="button" data-flow-action="offer-decline" data-offer-id="'+esc(o.id)+'">رفض</button></div></article>';
  }).join("");
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · المندوب</div><h1>لوحة المندوب</h1>'+noticeHtml()+button("تحديث العروض","refresh-courier")+
    '<div class="line"><span>اعتماد الحساب</span><b>'+(p?.approval_status==="approved"?"معتمد":"بانتظار الاعتماد")+'</b></div>'+
    '<div class="line"><span>حالة الاتصال</span><b>'+(p?.is_online?"متصل":"غير متصل")+'</b></div>'+
    '<div class="line"><span>الجهاز المعتمد</span><b>'+(state.courierDeviceStatus==="bound"?"مرتبط":state.courierDeviceStatus==="pending_approval"?"بانتظار موافقة الإدارة":"غير متحقق")+"</b></div>"+
    '<div class="flow-actions">'+button(p?.is_online?"إيقاف استقبال الطلبات":"متاح لاستقبال الطلبات","courier-online",p?.approval_status!=="approved"||state.courierDeviceStatus!=="bound")+
    button("تحديث موقعي","courier-location",p?.approval_status!=="approved")+
    '<button class="btn" type="button" data-flow-action="courier-emergency">زر الطوارئ</button></div>'+
    '<div class="notice">زر الطوارئ يسجل بلاغاً لدى إدارة مشوار ويوقف استقبال عروض جديدة. لا يتصل بخدمات الطوارئ.</div>'+
    '<div class="section-title"><h2>عروض التوصيل</h2><small>'+state.courierOffers.length+' عرض</small></div>'+
    (offers||'<div class="empty-state">لا توجد عروض توصيل حالياً.</div>')+'</section>';
}
function courierEarningsPage() {
  const e=state.courierEarnings||{};
  return '<section class="panel flow-panel"><h1>الأرباح والمستحقات</h1>'+noticeHtml()+
    '<div class="cards">'+
    '<div class="stat-card"><span>إجمالي المستحق</span><div class="stat-value">'+money(e.earned_sdg)+'</div></div>'+
    '<div class="stat-card"><span>المدفوع</span><div class="stat-value">'+money(e.paid_sdg)+'</div></div>'+
    '<div class="stat-card"><span>المتبقي</span><div class="stat-value">'+money(e.unpaid_sdg)+'</div></div></div>'+
    '<p class="sub">المستحق يشمل حصة المندوب من رسوم التوصيل والإكراميات للطلبات المكتملة.</p></section>';
}
function courierHistoryPage() {
  const rows=(state.courierEarnings?.orders||[]).map(o=>'<div class="line"><span>طلب #'+esc(o.order_number)+'</span><b>'+money(Number(o.courier_share_sdg||0)+Number(o.tip_sdg||0))+'</b></div>').join("");
  return '<section class="panel flow-panel"><h1>سجل التوصيل</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد توصيلات مكتملة بعد.</div>')+'</section>';
}
let supabaseMfaClient=null;
let courierPollTimer=null;
let courierLocationTimer=null;
let adminPollTimer=null;
async function getSupabaseMfaClient() {
  if(!supabaseMfaClient) {
    const sdk=await import("https://esm.sh/@supabase/supabase-js@2.120.0");
    supabaseMfaClient=sdk.createClient(cfg().supabaseUrl,cfg().publishableKey,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
  }
  if(state.session?.access_token) {
    const current=await supabaseMfaClient.auth.getSession();
    if(current.data.session?.access_token!==state.session.access_token) {
      await supabaseMfaClient.auth.setSession({access_token:state.session.access_token,refresh_token:state.session.refresh_token});
    }
  }
  return supabaseMfaClient;
}
async function loadMfa() {
  if(state.mfaLoaded)return;
  state.mfaLoaded=true;
  const client=await getSupabaseMfaClient();
  const [factors,aal]=await Promise.all([client.auth.mfa.listFactors(),client.auth.mfa.getAuthenticatorAssuranceLevel()]);
  if(factors.error)throw factors.error;
  if(aal.error)throw aal.error;
  state.mfaFactors=[...(factors.data.totp||[]),...(factors.data.phone||[])];
  state.mfaAal=aal.data;
}
function mfaPage() {
  const verified=state.mfaFactors.filter(f=>f.status==="verified"&&f.factor_type==="totp");
  const enroll=state.mfaEnroll;
  const qr=enroll?.totp?.qr_code?'<img class="mfa-qr" alt="رمز QR لتطبيق المصادقة" src="'+esc(enroll.totp.qr_code)+'"/>':"";
  const challenge=state.mfaChallengeId?'<form id="flow-mfa-verify-form"><label class="flow-field"><span>رمز تطبيق المصادقة (6 أرقام)</span><input name="code" inputmode="numeric" pattern="[0-9]{6,10}" minlength="6" maxlength="10" required /></label><button class="btn" type="submit">تحقق من الرمز</button></form>':"";
  const setup=enroll?'<div class="notice">امسح الرمز بتطبيق Authenticator، أو أدخل المفتاح يدوياً:<br><strong>'+esc(enroll.totp.secret)+'</strong></div>'+qr+challenge:
    (verified.length?'<p class="sub">تم تسجيل تطبيق مصادقة. تحقق من رمز التطبيق لإكمال دخول المالك.</p>'+button("إرسال تحدي المصادقة","mfa-challenge")+
      (state.mfaChallengeId?challenge:""):
      '<p class="sub">فعّل تطبيق مصادقة مثل Google Authenticator أو Apple Passwords. هذه الخطوة مجانية ولا تحتاج SMS.</p>'+button("إعداد تطبيق المصادقة","mfa-enroll"));
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · أمان المالك</div><h1>المصادقة الثنائية</h1>'+noticeHtml()+
    (state.mfaError?'<div class="notice">'+esc(state.mfaError)+'</div>':"")+
    '<div class="line"><span>مستوى الجلسة</span><b>'+esc(state.mfaAal?.currentLevel||currentAal())+'</b></div>'+
    (state.mfaAal?.currentLevel==="aal2"?'<div class="pill">تم التحقق من المصادقة الثنائية</div>':setup)+
    '<p class="sub">الإجراءات الحساسة في لوحة المالك محمية على الخادم ولا تعمل قبل الوصول إلى aal2.</p></section>';
}
function adminPage() {
  const x=state.adminOverview||{};
  const mfaNotice=state.profile?.role==="owner"&&currentAal()!=="aal2"?'<div class="notice">المصادقة الثنائية TOTP مطلوبة لمالك المنصة قبل تنفيذ إجراءات التوزيع والاعتمادات المالية. الإجراءات الحساسة محمية على مستوى قاعدة البيانات.</div>':"";
  return '<section class="panel flow-panel"><div class="eyebrow">MISHWAR · الإدارة</div><h1>مركز التحكم</h1>'+noticeHtml()+mfaNotice+button("تحديث المؤشرات","refresh-admin")+
    '<div class="cards"><div class="stat-card"><span>الطلبات</span><div class="stat-value">'+(x.orders??"—")+'</div></div>'+
    '<div class="stat-card"><span>المنشآت</span><div class="stat-value">'+(x.stores??"—")+'</div></div>'+
    '<div class="stat-card"><span>المندوبون المتصلون</span><div class="stat-value">'+(x.online_couriers??"—")+'</div></div>'+
    '<div class="stat-card"><span>بلاغات مفتوحة</span><div class="stat-value">'+(x.open_incidents??"—")+'</div></div><div class="stat-card"><span>تنبيهات توزيع</span><div class="stat-value">'+(x.dispatch_alerts??"—")+'</div></div></div>'+
    '<div class="section-title"><h2>طوابير الإدارة</h2></div>'+
    '<div class="flow-actions"><a class="btn nav-item" href="/admin/couriers">إدارة المندوبين</a><a class="btn nav-item" href="/admin/dispatch">توزيع الطلبات</a><a class="btn nav-item" href="/admin/incidents">بلاغات الطوارئ</a><a class="btn nav-item" href="/admin/alerts">تنبيهات التوزيع</a><a class="btn nav-item" href="/admin/device-requests">طلبات تغيير الأجهزة</a><a class="btn nav-item" href="/admin/payment-profiles">اعتماد الحسابات البنكية</a><a class="btn nav-item" href="/admin/security/mfa">أمان المالك</a></div></section>';
}
function adminCouriersPage() {
  const rows=state.adminCouriers.map(c=>{
    const p=Array.isArray(c.profiles)?c.profiles[0]:c.profiles;
    return '<div class="line"><div><strong>'+esc(p?.display_name||c.user_id)+'</strong><small>'+esc(p?.phone_e164||"")+' · '+esc(c.vehicle_type)+' · '+esc(c.vehicle_plate)+'</small></div><span class="pill">'+(c.is_online?"متصل":"غير متصل")+'</span></div>';
  }).join("");
  return '<section class="panel flow-panel"><h1>المندوبون</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا يوجد مندوبون معتمدون.</div>')+'</section>';
}
function adminDispatchPage() {
  const rows=state.adminReadyOrders.map(o=>'<article class="panel"><div class="line"><strong>طلب #'+esc(o.order_number)+'</strong><span class="pill">جاهز</span></div>'+
    '<div class="line"><span>المنشأة</span><b>'+esc(o.store_name_snapshot)+'</b></div>'+
    '<div class="line"><span>عنوان التسليم</span><b>'+esc(o.delivery_address_snapshot?.address_text||"")+'</b></div>'+
    '<div class="line"><span>رسوم التوصيل</span><b>'+money(o.delivery_fee_sdg)+'</b></div>'+
    '<button class="btn" type="button" data-flow-action="dispatch-order" data-order-id="'+esc(o.id)+'">توزيع تلقائي لأقرب مندوب</button></article>').join("");
  return '<section class="panel flow-panel"><h1>توزيع الطلبات الجاهزة</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد طلبات جاهزة تنتظر مندوباً.</div>')+'</section>';
}
function adminIncidentsPage() {
  const rows=state.adminIncidents.map(x=>'<div class="line"><div><strong>'+esc((Array.isArray(x.profiles)?x.profiles[0]:x.profiles)?.display_name||x.user_id)+'</strong><small>'+esc(x.reason)+' · '+new Date(x.created_at).toLocaleString("ar")+'</small></div><span class="pill">مفتوح</span></div>').join("");
  return '<section class="panel flow-panel"><h1>بلاغات الطوارئ</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد بلاغات مفتوحة.</div>')+'</section>';
}
function adminAlertsPage() {
  const rows=state.adminAlerts.map(x=>'<div class="line"><div><strong>طلب #'+esc(x.order_id)+'</strong><small>'+esc(x.message)+' · '+new Date(x.created_at).toLocaleString("ar")+'</small></div><span class="pill">مفتوح</span></div>').join("");
  return '<section class="panel flow-panel"><h1>تنبيهات التوزيع</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد تنبيهات توزيع مفتوحة.</div>')+'</section>';
}
function adminDeviceRequestsPage() {
  const rows=state.adminDeviceRequests.map(x=>{
    const cp=Array.isArray(x.courier_profiles)?x.courier_profiles[0]:x.courier_profiles;
    const p=Array.isArray(cp?.profiles)?cp.profiles[0]:cp?.profiles;
    return '<div class="line"><div><strong>'+esc(p?.display_name||x.courier_user_id)+'</strong><small>'+esc(p?.phone_e164||"")+' · '+new Date(x.requested_at).toLocaleString("ar")+'</small></div><button class="btn" type="button" data-flow-action="approve-device" data-courier-id="'+esc(x.courier_user_id)+'" data-request-id="'+esc(x.id)+'">اعتماد الجهاز الجديد</button></div>';
  }).join("");
  return '<section class="panel flow-panel"><h1>طلبات تغيير جهاز المندوب</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد طلبات تغيير جهاز معلقة.</div>')+'</section>';
}
function adminPaymentProfilesPage() {
  const rows=state.adminPaymentProfiles.map(p=>'<div class="line"><div><strong>'+esc((Array.isArray(p.stores)?p.stores[0]:p.stores)?.name||p.store_id)+'</strong><small>'+esc(p.bank_name)+' · '+esc(p.account_name)+' · '+esc(p.account_number)+'</small></div>'+
    '<button class="btn" type="button" data-flow-action="verify-payment-profile" data-store-id="'+esc(p.store_id)+'">اعتماد الحساب</button></div>').join("");
  return '<section class="panel flow-panel"><h1>اعتماد الحسابات البنكية</h1>'+noticeHtml()+(rows||'<div class="empty-state">لا توجد حسابات بانتظار الاعتماد.</div>')+'</section>';
}
function stopCourierLive() {
  if(courierPollTimer){clearInterval(courierPollTimer);courierPollTimer=null;}
  if(courierLocationTimer){clearInterval(courierLocationTimer);courierLocationTimer=null;}
}
function stopAdminLive(){if(adminPollTimer){clearInterval(adminPollTimer);adminPollTimer=null;}}
function startAdminLive(path,rerender){
  if(!path.startsWith("/admin")){stopAdminLive();return;}
  if(!adminPollTimer)adminPollTimer=setInterval(async()=>{
    state.adminAttempted=false;
    await loadAdminData(rerender);
  },15000);
}
function startCourierLive(path,rerender) {
  if(!path.startsWith("/courier")||!state.courierProfile?.is_online){stopCourierLive();return;}
  if(!courierPollTimer) courierPollTimer=setInterval(async()=>{
    try { const result=await api("/courier/offers");state.courierOffers=result.offers||[];rerender(); } catch {}
  },15000);
  if(!courierLocationTimer) courierLocationTimer=setInterval(async()=>{
    try { const pos=await getPosition();await api("/courier/location",{method:"POST",body:pos}); } catch {}
  },15000);
}
async function courierDeviceHash() {
  let id=localStorage.getItem("mishwar-courier-device-id");
  if(!id){const bytes=new Uint8Array(24);crypto.getRandomValues(bytes);id=Array.from(bytes).map(x=>x.toString(16).padStart(2,"0")).join("");localStorage.setItem("mishwar-courier-device-id",id);}
  const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(id));
  return Array.from(new Uint8Array(digest)).map(x=>x.toString(16).padStart(2,"0")).join("");
}
async function loadCourierData(rerender) {
  if(state.courierAttempted)return;
  state.courierAttempted=true;
  try {
    const fingerprint_hash=await courierDeviceHash();
    const device=await api("/courier/device/bind",{method:"POST",body:{fingerprint_hash}});
    state.courierDeviceStatus=device.status||"unknown";
    const results=await Promise.all([api("/courier/profile"),api("/courier/offers"),api("/courier/earnings")]);
    state.courierProfile=results[0].courier; state.courierOffers=results[1].offers||[]; state.courierEarnings=results[2];
  } catch(e) { notice(statusMessage(e)); }
  rerender();
}
async function loadAdminData(rerender) {
  if(state.adminAttempted)return;
  state.adminAttempted=true;
  try {
    const results=await Promise.all([api("/admin/overview"),api("/admin/couriers"),api("/admin/orders/ready"),api("/admin/incidents"),api("/admin/payment-profiles"),api("/admin/alerts"),api("/admin/device-requests")]);
    state.adminOverview=results[0];state.adminCouriers=results[1].couriers||[];state.adminReadyOrders=results[2].orders||[];
    state.adminIncidents=results[3].incidents||[];state.adminPaymentProfiles=results[4].payment_profiles||[];state.adminAlerts=results[5].alerts||[];state.adminDeviceRequests=results[6].requests||[];
  } catch(e) { notice(statusMessage(e)); }
  rerender();
}
function getPosition() {
  return new Promise((resolve,reject)=>{
    if(!navigator.geolocation)return reject(new Error("LOCATION_UNAVAILABLE"));
    navigator.geolocation.getCurrentPosition(pos=>resolve({latitude:pos.coords.latitude,longitude:pos.coords.longitude,accuracy_m:pos.coords.accuracy}),reject,{enableHighAccuracy:true,timeout:12000,maximumAge:15000});
  });
}
function render(path) {
  if (path.startsWith("/merchant")) { if(path==="/merchant/settings") return merchantSettingsPage(); if(path==="/merchant"||path==="/merchant/orders") return merchantPage(); }
  if (path.startsWith("/courier")) { if(path==="/courier/earnings") return courierEarningsPage(); if(path==="/courier/history") return courierHistoryPage(); if(path==="/courier"||path==="/courier/profile") return courierPage(); }
  if (path==="/admin/security/mfa") return mfaPage();
  if (path.startsWith("/admin")) { if(path==="/admin/couriers") return adminCouriersPage(); if(path==="/admin/dispatch") return adminDispatchPage(); if(path==="/admin/incidents") return adminIncidentsPage(); if(path==="/admin/alerts") return adminAlertsPage(); if(path==="/admin/device-requests") return adminDeviceRequestsPage(); if(path==="/admin/payment-profiles") return adminPaymentProfilesPage(); if(path==="/admin") return adminPage(); }
  if (path==="/login") return loginPage();
  if (path==="/register") return registerPage();
  if (path.startsWith("/customer/store/")) return storePage();
  if (path==="/customer/cart") return cartPage();
  if (path==="/customer/addresses") return addressesPage();
  if (path==="/customer/orders") return ordersPage();
  if (path==="/customer/account") return accountPage();
  if (path.startsWith("/customer/order/")) return orderPage();
  return null;
}
async function loadProfile() { try { await profile(); } catch { clearSession(); } }
async function loadStore(slug,rerender) {
  if (state.storeLoading || state.storeSlug===slug && state.storeLoaded) return;
  state.storeLoading=true; state.storeLoaded=false; state.storeSlug=slug; state.store=null; state.products=[]; rerender();
  try {
    const catalog=await api("/catalog/stores");
    const found=(catalog.stores||[]).find(s=>s.slug===slug);
    if (!found) throw new Error("STORE_NOT_AVAILABLE");
    const result=await Promise.all([api("/catalog/stores/"+encodeURIComponent(found.id)),api("/catalog/stores/"+encodeURIComponent(found.id)+"/products")]);
    state.store=result[0].store; state.products=result[1].products||[];
  } catch(e) { notice(statusMessage(e)); }
  state.storeLoading=false; state.storeLoaded=true; rerender();
}
async function loadAddresses(rerender) {
  if (!state.session || state.addressesAttempted) return;
  state.addressesAttempted=true;
  try { state.addresses=(await api("/addresses")).addresses||[]; state.addressesLoaded=true; }
  catch(e) { notice(statusMessage(e)); }
  rerender();
}
async function loadOrders(rerender) {
  if (!state.session || state.ordersAttempted) return;
  state.ordersAttempted=true;
  try { state.orders=(await api("/orders")).orders||[]; state.ordersLoaded=true; }
  catch(e) { notice(statusMessage(e)); }
  rerender();
}
async function loadOrder(id,rerender) {
  if (state.orderLoading || state.orderId===id && state.orderLoaded) return;
  state.orderLoading=true; state.orderLoaded=false; state.orderId=id; state.order=null; rerender();
  try { state.order=(await api("/orders/"+encodeURIComponent(id))).order; }
  catch(e) { notice(statusMessage(e)); }
  state.orderLoading=false; state.orderLoaded=true; rerender();
}
async function guard(path,navigate,rerender) {
  const rolePath=path.startsWith("/admin")?"admin":path.startsWith("/merchant")?"merchant":path.startsWith("/courier")?"courier":null;
  const protectedCustomer=["/customer/orders","/customer/addresses","/customer/account"].includes(path)||path.startsWith("/customer/order/");
  if (!rolePath&&!protectedCustomer) return;
  if (!state.session) { navigate("/login?next="+encodeURIComponent(path)); return; }
  if (state.roleCheck===path) return;
  state.roleCheck=path;
  try {
    const p=await profile();
    const allowed=rolePath==="admin"?(p.role==="owner"||p.role==="staff"):rolePath==="merchant"?p.role==="merchant":rolePath==="courier"?p.role==="courier":p.role==="customer";
    if (!allowed) { notice("هذه الواجهة غير متاحة لهذا الحساب."); navigate("/customer"); return; }
    if (p.status!=="active" && path!=="/customer/account") { notice("حسابك بانتظار التحقق والموافقة. لن يتم قبول عمليات تشغيلية قبل التفعيل."); navigate("/customer/account"); return; }
  } catch { clearSession(); navigate("/login?next="+encodeURIComponent(path)); }
  finally { state.roleCheck=""; }
}
async function afterRender(path,rerender,navigate) {
  const rolePath=path.startsWith("/admin")?"admin":path.startsWith("/merchant")?"merchant":path.startsWith("/courier")?"courier":null;
  const protectedCustomer=["/customer/orders","/customer/addresses","/customer/account"].includes(path)||path.startsWith("/customer/order/");
  if(rolePath||protectedCustomer) {
    await guard(path,navigate,rerender);
    if(!state.session||!state.profile)return;
    if(rolePath) {
      const allowed=rolePath==="admin"?(state.profile.role==="owner"||state.profile.role==="staff"):state.profile.role===rolePath;
      if(!allowed||state.profile.status!=="active")return;
    } else if(state.profile.role!=="customer"||(state.profile.status!=="active"&&path!=="/customer/account")) return;
  }
  if (path.startsWith("/merchant")) await loadMerchantData(rerender);
  if (path.startsWith("/courier")) { await loadCourierData(rerender); startCourierLive(path,rerender); } else stopCourierLive();
  if (path.startsWith("/admin")) { await loadAdminData(rerender); startAdminLive(path,rerender); } else stopAdminLive();
  if (path==="/admin/security/mfa") { try { await loadMfa(); } catch(e) { state.mfaError=e.message||"تعذر تحميل المصادقة الثنائية."; } rerender(); }
  if (path.startsWith("/customer/store/")) await loadStore(decodeURIComponent(path.split("/").pop()),rerender);
  if (path==="/customer/cart"||path==="/customer/addresses") await loadAddresses(rerender);
  if (path==="/customer/orders") await loadOrders(rerender);
  if (path==="/customer/account") await loadProfile();
  if (path.startsWith("/customer/order/")) await loadOrder(decodeURIComponent(path.split("/").pop()),rerender);
}
async function submit(event,navigate) {
  const form=event.target;
  if (!(form instanceof HTMLFormElement)) return false;
  if (form.id==="flow-login-form") {
    event.preventDefault(); state.busy=true; notice("");
    try {
      const fd=new FormData(form); const identifier=String(fd.get("identifier")||"").trim(); const password=String(fd.get("password")||"");
      const credential=identifier.includes("@")?{email:identifier,password}:{phone:identifier,password};
      saveSession(await authRequest("token?grant_type=password",credential));
      const next=form.dataset.next||"/customer";
      await profile();
      if(state.profile?.role==="owner") {
        try { const client=await getSupabaseMfaClient(); const aal=await client.auth.mfa.getAuthenticatorAssuranceLevel(); if(aal.data?.nextLevel==="aal2"&&aal.data?.currentLevel!=="aal2"){navigate("/admin/security/mfa");return;} } catch {}
      }
      navigate(next);
    } catch(e) { notice(statusMessage(e)); state.busy=false; navigate("/login?next="+encodeURIComponent(form.dataset.next||"/customer")); }
    return true;
  }
  if (form.id==="flow-register-form") {
    event.preventDefault(); state.busy=true; notice("");
    try {
      const fd=new FormData(form);
      const result=await authRequest("signup",{...(String(fd.get("identifier")||"").includes("@")?{email:String(fd.get("identifier")||"").trim()}:{phone:String(fd.get("identifier")||"").trim()}),password:String(fd.get("password")||""),data:{display_name:String(fd.get("display_name")||"").trim()}});
      if (result.access_token) { saveSession(result); await profile(); notice("تم إنشاء الحساب. حالة الحساب بانتظار التحقق قبل تفعيل الطلبات."); }
      else notice("تم إرسال طلب التسجيل. أكمل تأكيد البريد أو رمز الهاتف المرسل من قناة التحقق المفعّلة ثم سجّل الدخول.");
    } catch(e) { notice(statusMessage(e)); }
    state.busy=false; navigate("/register"); return true;
  }
  if (form.id==="flow-address-form") {
    event.preventDefault(); state.busy=true;
    try {
      const fd=new FormData(form);
      const result=await api("/addresses",{method:"POST",body:{
        label:String(fd.get("label")||"").trim(),address_text:String(fd.get("address_text")||"").trim(),
        latitude:Number(fd.get("latitude")),longitude:Number(fd.get("longitude")),
        building:String(fd.get("building")||""),notes:String(fd.get("notes")||"")
      }});
      state.addresses.unshift(result.address); state.addressesLoaded=true; notice("تم حفظ العنوان.");
    } catch(e) { notice(statusMessage(e)); }
    state.busy=false; navigate("/customer/addresses"); return true;
  }
  if (form.id==="flow-mfa-verify-form") {
    event.preventDefault(); state.busy=true; state.mfaError="";
    try {
      const fd=new FormData(form), code=String(fd.get("code")||"").trim();
      const client=await getSupabaseMfaClient();
      const factors=await client.auth.mfa.listFactors();
      if(factors.error)throw factors.error;
      const factor=state.mfaEnroll?.id?state.mfaEnroll:(factors.data.totp||[]).find(x=>x.id===state.mfaFactorId)||(factors.data.totp||[]).find(x=>x.status==="verified");
      if(!factor)throw new Error("لم يتم العثور على تطبيق مصادقة مسجل.");
      let challengeId=state.mfaChallengeId;
      if(!challengeId){const ch=await client.auth.mfa.challenge({factorId:factor.id});if(ch.error)throw ch.error;challengeId=ch.data.id;}
      const verified=await client.auth.mfa.verify({factorId:factor.id,challengeId,code});
      if(verified.error)throw verified.error;
      const current=await client.auth.getSession();
      if(current.data.session)saveSession(current.data.session);
      state.profile=null; await profile(); state.mfaEnroll=null;state.mfaChallengeId="";state.mfaFactorId="";state.mfaLoaded=false;state.adminAttempted=false;
      await loadMfa(); notice("تم التحقق من المصادقة الثنائية. يمكنك الآن استخدام إجراءات المالك.");
    } catch(e) { state.mfaError=e.message||"رمز التحقق غير صحيح."; }
    state.busy=false; navigate(state.mfaAal?.currentLevel==="aal2"?"/admin":"/admin/security/mfa"); return true;
  }
  if (form.id==="flow-payment-profile-form") {
    event.preventDefault(); state.busy=true;
    try {
      const fd=new FormData(form);
      const result=await api("/merchant/stores/"+encodeURIComponent(form.dataset.storeId)+"/payment-profile",{method:"POST",body:{
        bank_name:String(fd.get("bank_name")||"").trim(),account_name:String(fd.get("account_name")||"").trim(),
        account_number:String(fd.get("account_number")||"").trim(),transfer_instructions:String(fd.get("transfer_instructions")||"").trim()
      }});
      state.paymentProfile=result.payment_profile; notice("تم حفظ بيانات التحويل. تنتظر اعتماد الإدارة قبل استقبال الطلبات.");
    } catch(e) { notice(statusMessage(e)); }
    state.busy=false; state.merchantAttempted=false; navigate("/merchant/settings"); return true;
  }
  if (form.id==="flow-receipt-form") {
    event.preventDefault(); state.busy=true;
    try {
      const fd=new FormData(form);
      const result=await api("/orders/"+encodeURIComponent(form.dataset.orderId)+"/receipt",{method:"POST",body:fd});
      notice("تم استلام الإيصال وإحالته للمراجعة. لا يعتبر الدفع مؤكداً حتى تعتمد المنشأة الإيصال.");
      state.order=null; state.orderId="";
      await loadOrder(form.dataset.orderId,()=>{});
    } catch(e) { notice(statusMessage(e)); }
    state.busy=false; navigate("/customer/order/"+encodeURIComponent(form.dataset.orderId)); return true;
  }
  return false;
}
async function click(event,navigate,rerender) {
  const target=event.target.closest("[data-flow-action]");
  if (!target) return false;
  const action=target.dataset.flowAction;
  if (action==="add-product") {
    const product=state.products.find(p=>p.id===target.dataset.productId);
    if (!product||!state.store) return true;
    if (state.cart.storeId && state.cart.storeId!==state.store.id) { notice("يمكن أن تحتوي السلة على منتجات منشأة واحدة فقط. أفرغ السلة قبل اختيار منشأة أخرى."); rerender(); return true; }
    state.cart.storeId=state.store.id; state.cart.storeName=state.store.name;
    const existing=state.cart.items.find(x=>x.id===product.id);
    if (existing) existing.quantity++; else state.cart.items.push({...product,quantity:1});
    localStorage.setItem("mishwar-cart",JSON.stringify(state.cart)); notice("تمت إضافة المنتج إلى السلة."); rerender(); return true;
  }
  if (action==="qty-plus"||action==="qty-minus") {
    const item=state.cart.items.find(x=>x.id===target.dataset.productId);
    if (item) { item.quantity += action==="qty-plus"?1:-1; if(item.quantity<=0)state.cart.items=state.cart.items.filter(x=>x.id!==item.id); }
    if (!state.cart.items.length) state.cart={storeId:null,storeName:"",items:[]};
    localStorage.setItem("mishwar-cart",JSON.stringify(state.cart)); rerender(); return true;
  }
  if (action==="open-cart") { navigate("/customer/cart"); return true; }
  if (action==="checkout") {
    if (!state.session) { navigate("/login?next=%2Fcustomer%2Fcart"); return true; }
    state.busy=true; notice("");
    try {
      const p=await profile();
      if (p.status!=="active") throw new Error("ACCOUNT_NOT_ACTIVE");
      const addressId=document.querySelector("#flow-address")?.value;
      if (!addressId) throw new Error("ADDRESS_NOT_FOUND");
      const tip=Number(document.querySelector("#flow-tip")?.value||0);
      const key=localStorage.getItem("mishwar-checkout-key")||uuid();
      localStorage.setItem("mishwar-checkout-key",key);
      const result=await api("/orders",{method:"POST",body:{
        store_id:state.cart.storeId,address_id:addressId,
        items:state.cart.items.map(x=>({product_id:x.id,quantity:x.quantity})),
        tip_sdg:tip,idempotency_key:key
      }});
      const order=result.order;
      localStorage.setItem(lastOrderKey,JSON.stringify(order));
      localStorage.removeItem("mishwar-checkout-key");
      state.cart={storeId:null,storeName:"",items:[]}; localStorage.removeItem("mishwar-cart");
      state.ordersLoaded=false; state.ordersAttempted=false; navigate("/customer/order/"+encodeURIComponent(order.order_id));
    } catch(e) { notice(statusMessage(e)); state.busy=false; rerender(); }
    return true;
  }
  if (action==="logout") {
    try { if(state.session) await fetch(base()+"/auth/v1/logout",{method:"POST",headers:headers()}); } catch {}
    clearSession(); state.addresses=[];state.addressesLoaded=false;state.addressesAttempted=false;state.orders=[];state.ordersLoaded=false;state.ordersAttempted=false;
    notice("تم تسجيل الخروج."); navigate("/customer"); return true;
  }
  if(action==="mfa-enroll") {
    state.mfaError="";
    try { const client=await getSupabaseMfaClient(); const result=await client.auth.mfa.enroll({factorType:"totp",friendlyName:"Mishwar Owner"}); if(result.error)throw result.error; state.mfaEnroll=result.data;state.mfaFactorId=result.data.id; const challenge=await client.auth.mfa.challenge({factorId:result.data.id});if(challenge.error)throw challenge.error;state.mfaChallengeId=challenge.data.id; }
    catch(e){state.mfaError=e.message||"تعذر بدء إعداد المصادقة الثنائية.";}
    rerender(); return true;
  }
  if(action==="mfa-challenge") {
    state.mfaError="";
    try {
      const client=await getSupabaseMfaClient();const factors=await client.auth.mfa.listFactors();if(factors.error)throw factors.error;
      const factor=(factors.data.totp||[]).find(x=>x.status==="verified");if(!factor)throw new Error("لا يوجد تطبيق مصادقة موثق.");
      state.mfaFactorId=factor.id;const challenge=await client.auth.mfa.challenge({factorId:factor.id});if(challenge.error)throw challenge.error;
      state.mfaChallengeId=challenge.data.id;
    } catch(e){state.mfaError=e.message||"تعذر إرسال تحدي المصادقة.";}
    rerender(); return true;
  }
  if(action==="approve-device") {
    try { await api("/admin/couriers/"+encodeURIComponent(target.dataset.courierId)+"/approve-device",{method:"POST",body:{request_id:target.dataset.requestId}});notice("تم اعتماد الجهاز الجديد للمندوب.");state.adminAttempted=false; }
    catch(e){notice(statusMessage(e));}
    await loadAdminData(rerender);rerender();return true;
  }
  if(action==="refresh-merchant"){state.merchantAttempted=false;await loadMerchantData(rerender);return true;}
  if(action==="refresh-courier"){state.courierAttempted=false;await loadCourierData(rerender);return true;}
  if(action==="refresh-admin"){state.adminAttempted=false;await loadAdminData(rerender);return true;}
  if (action==="offer-accept"||action==="offer-decline") {
    state.busy=true;
    try { await api("/courier/offers/"+encodeURIComponent(target.dataset.offerId)+"/respond",{method:"POST",body:{decision:action==="offer-accept"?"accepted":"declined"}}); notice(action==="offer-accept"?"تم قبول العرض.":"تم رفض العرض."); state.courierAttempted=false; }
    catch(e){notice(statusMessage(e));}
    state.busy=false; await loadCourierData(rerender); rerender(); return true;
  }
  if(action==="courier-online") {
    state.busy=true;
    try {
      const online=!(state.courierProfile?.is_online);
      if(online&&state.courierDeviceStatus!=="bound")throw new Error("COURIER_DEVICE_CHANGE_PENDING");
      if(online){const pos=await getPosition();await api("/courier/location",{method:"POST",body:pos});}
      await api("/courier/availability",{method:"POST",body:{is_online:online}});
      state.courierAttempted=false; notice(online?"أصبحت متاحاً. سيُحدّث التطبيق موقعك كل 15 ثانية أثناء الاتصال.":"تم إيقاف استقبال الطلبات.");
    } catch(e){notice(statusMessage(e));}
    state.busy=false; await loadCourierData(rerender); rerender(); return true;
  }
  if(action==="courier-location") {
    try { const pos=await getPosition(); await api("/courier/location",{method:"POST",body:pos}); notice("تم تحديث موقعك."); }
    catch(e){notice("تعذر تحديث الموقع. تحقق من إذن الموقع وحاول مرة أخرى.");}
    rerender(); return true;
  }
  if(action==="courier-emergency") {
    if(!window.confirm("سيتم تسجيل بلاغ لدى إدارة مشوار وإيقاف استقبال عروض جديدة. هل تريد المتابعة؟")) return true;
    let pos={}; try { pos=await getPosition(); } catch {}
    try { await api("/courier/emergency",{method:"POST",body:{reason:"بلاغ طوارئ من تطبيق المندوب",latitude:pos.latitude,longitude:pos.longitude}}); notice("تم تسجيل البلاغ في قائمة إدارة مشوار وإيقاف استقبال عروض جديدة."); state.courierAttempted=false; }
    catch(e){notice(statusMessage(e));}
    await loadCourierData(rerender); rerender(); return true;
  }
  if(action==="dispatch-order") {
    try {
      const result=await api("/admin/orders/"+encodeURIComponent(target.dataset.orderId)+"/dispatch",{method:"POST"});
      notice(result.offer?"تم إرسال العرض لأقرب مندوب متاح لمدة 60 ثانية.":"لا يوجد مندوب مؤهل حالياً. سيواصل النظام البحث تلقائياً.");
      state.adminAttempted=false;
    } catch(e){notice(statusMessage(e));}
    await loadAdminData(rerender); rerender(); return true;
  }
  if(action==="verify-payment-profile") {
    try { await api("/admin/stores/"+encodeURIComponent(target.dataset.storeId)+"/verify-payment-profile",{method:"POST",body:{}}); notice("تم اعتماد بيانات التحويل البنكي."); state.adminAttempted=false; }
    catch(e){notice(statusMessage(e));}
    await loadAdminData(rerender); rerender(); return true;
  }
  if (action==="verify-payment"||action==="reject-payment") {
    state.busy=true;
    try {
      await api("/merchant/orders/"+encodeURIComponent(target.dataset.orderId)+"/verify-payment",{method:"POST",body:{
        receipt_id:target.dataset.receiptId,decision:action==="verify-payment"?"verified":"rejected"
      }});
      notice(action==="verify-payment"?"تم اعتماد التحويل.":"تم رفض الإيصال.");
      state.merchantAttempted=false;
    } catch(e) { notice(statusMessage(e)); }
    state.busy=false; await loadMerchantData(rerender); rerender(); return true;
  }
  const transitions={"order-accept":["PLACED","ACCEPTED"],"order-prepare":["ACCEPTED","PREPARING"],"order-ready":["PREPARING","READY"]};
  if(transitions[action]) {
    state.busy=true;
    try {
      await api("/orders/"+encodeURIComponent(target.dataset.orderId)+"/transition",{method:"POST",body:{
        expected_status:transitions[action][0],next_status:transitions[action][1]
      }});
      notice("تم تحديث حالة الطلب."); state.merchantAttempted=false;
    } catch(e) { notice(statusMessage(e)); }
    state.busy=false; await loadMerchantData(rerender); rerender(); return true;
  }
  if (action==="reload-store") { state.store=null;state.storeSlug="";state.storeLoading=false;state.storeLoaded=false;afterRender(location.pathname,rerender,navigate); return true; }
  return false;
}
export const MishwarFlow={render,afterRender,handleSubmit:submit,handleClick:click};
