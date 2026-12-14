import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, idempotency-key",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
};

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

function safeError(message: string) {
  const known = [
    "AUTH_REQUIRED", "INVALID_SESSION", "ORDER_NOT_FOUND", "ORDER_STATE_CONFLICT",
    "ORDER_TRANSITION_FORBIDDEN", "ORDER_TRANSITION_NOT_ALLOWED", "PAYMENT_NOT_VERIFIED",
    "HANDOVER_QR_REQUIRED", "HANDOVER_FORBIDDEN", "HANDOVER_LOCKED", "INVALID_HANDOVER_CODE",
    "STORE_NOT_AVAILABLE", "ADDRESS_NOT_FOUND", "CITY_NOT_AVAILABLE", "STORE_LOCATION_UNAVAILABLE",
    "INVALID_TIP", "INVALID_IDEMPOTENCY_KEY", "INVALID_ORDER_ITEMS", "INVALID_ORDER_ITEM",
    "PRODUCT_NOT_AVAILABLE", "MINIMUM_ORDER_NOT_MET", "MAX_DELIVERY_DISTANCE_EXCEEDED",
    "STORE_PAYMENT_DETAILS_MISSING", "ORDER_NOT_AWAITING_PAYMENT", "RECEIPT_AMOUNT_MISMATCH",
    "DUPLICATE_RECEIPT", "PAYMENT_VERIFICATION_FORBIDDEN", "RECEIPT_NOT_FOUND", "ACCOUNT_NOT_ACTIVE",
    "INVALID_RECEIPT_PATH", "INVALID_RECEIPT_HASH", "INVALID_TRANSACTION_REFERENCE", "INVALID_RECEIPT_AMOUNT",
    "RECEIPT_FILE_NOT_FOUND", "ORDER_NOT_AWAITING_PAYMENT", "STORE_PAYMENT_DETAILS_MISSING",
    "COURIER_NOT_ACTIVE", "COURIER_NOT_APPROVED", "COURIER_PROFILE_NOT_FOUND", "COURIER_LOCATION_REQUIRED", "INVALID_DEVICE_FINGERPRINT", "DEVICE_APPROVAL_FORBIDDEN", "DEVICE_REQUEST_NOT_FOUND", "OFFER_NOT_FOUND",
    "OFFER_ALREADY_RESPONDED", "OFFER_EXPIRED", "ORDER_ALREADY_ASSIGNED", "INVALID_OFFER_DECISION",
    "DISPATCH_FORBIDDEN", "OWNER_MFA_REQUIRED", "ORDER_NOT_READY_FOR_DISPATCH", "INCIDENT_REASON_REQUIRED", "INCIDENT_ORDER_NOT_ASSIGNED",
  ];
  return known.find((code) => message.includes(code)) ?? "REQUEST_FAILED";
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  const raw = await request.text();
  if (raw.length > 32768) throw new Error("BODY_TOO_LARGE");
  const value = JSON.parse(raw);
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("INVALID_BODY");
  return value as Record<string, unknown>;
}

function getClient(request: Request, url: string, key: string): SupabaseClient {
  const authorization = request.headers.get("Authorization") ?? "";
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: authorization ? { headers: { Authorization: authorization } } : {},
  });
}

async function requireUser(client: SupabaseClient, request: Request) {
  const authorization = request.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) throw new Error("AUTH_REQUIRED");
  const token = authorization.slice(7);
  const { data, error } = await client.auth.getUser(token);
  if (error || !data.user) throw new Error("INVALID_SESSION");
  return data.user;
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key) return reply(503, { error: "BACKEND_NOT_CONFIGURED" });

  const client = getClient(request, url, key);
  const route = new URL(request.url).pathname.replace(/\/$/, "");
  const segments = route.split("/").filter(Boolean);

  try {
    if (request.method === "GET" && route.endsWith("/health")) {
      const { error } = await client.from("cities").select("id", { head: true, count: "exact" }).limit(1);
      if (error) return reply(503, { status: "degraded", database: "unavailable" });
      return reply(200, { status: "ok", database: "connected" });
    }

    if (request.method === "GET" && route.endsWith("/catalog/cities")) {
      const { data, error } = await client.from("cities")
        .select("id,name_ar,name_en,slug").eq("is_active", true).order("name_ar");
      if (error) return reply(503, { error: "CITIES_UNAVAILABLE" });
      return reply(200, { cities: data ?? [] });
    }

    if (request.method === "GET" && segments.at(-3) === "stores" && segments.at(-1) === "products") {
      const storeId = segments.at(-2)!;
      const { data, error } = await client.from("products")
        .select("id,store_id,category_id,name_ar,name_en,description,price_sdg,image_path,requires_prescription")
        .eq("store_id", storeId).eq("is_available", true).eq("is_demo", false).order("name_ar");
      if (error) return reply(503, { error: "PRODUCTS_UNAVAILABLE" });
      return reply(200, { products: data ?? [] });
    }

    if (request.method === "GET" && segments.at(-2) === "stores" && segments.at(-1) !== "stores") {
      const storeId = segments.at(-1)!;
      const { data, error } = await client.from("stores")
        .select("id,city_id,vertical,name,slug,description,address_text,latitude,longitude,logo_path,cover_path,is_verified,minimum_order_sdg")
        .eq("id", storeId).maybeSingle();
      if (error) return reply(503, { error: "STORE_UNAVAILABLE" });
      if (!data) return reply(404, { error: "STORE_NOT_FOUND" });
      return reply(200, { store: data });
    }

    if (request.method === "GET" && route.endsWith("/catalog/stores")) {
      const params = new URL(request.url).searchParams;
      let query = client.from("stores")
        .select("id,city_id,vertical,name,slug,description,address_text,latitude,longitude,logo_path,cover_path,is_verified,minimum_order_sdg")
        .eq("status", "approved").eq("is_open", true).eq("is_demo", false).order("name");
      const cityId = params.get("city_id");
      const vertical = params.get("vertical");
      if (cityId) query = query.eq("city_id", cityId);
      if (vertical && ["restaurant", "pharmacy", "supermarket"].includes(vertical)) query = query.eq("vertical", vertical);
      const { data, error } = await query;
      if (error) return reply(503, { error: "CATALOG_UNAVAILABLE" });
      return reply(200, { stores: data ?? [] });
    }

    if (request.method === "GET" && route.endsWith("/addresses")) {
      const user = await requireUser(client, request);
      const { data, error } = await client.from("addresses")
        .select("id,label,address_text,latitude,longitude,building,floor,notes,created_at")
        .eq("user_id", user.id).order("created_at", { ascending: false });
      if (error) return reply(503, { error: "ADDRESSES_UNAVAILABLE" });
      return reply(200, { addresses: data ?? [] });
    }

    if (request.method === "POST" && route.endsWith("/addresses")) {
      const user = await requireUser(client, request);
      const body = await readJson(request);
      if (!body || typeof body.label !== "string" || typeof body.address_text !== "string" ||
          typeof body.latitude !== "number" || typeof body.longitude !== "number" ||
          Math.abs(body.latitude) > 90 || Math.abs(body.longitude) > 180 ||
          body.label.length > 60 || body.address_text.length > 300) {
        return reply(400, { error: "INVALID_ADDRESS" });
      }
      const { data, error } = await client.from("addresses").insert({
        user_id: user.id, label: body.label.trim(), address_text: body.address_text.trim(),
        latitude: body.latitude, longitude: body.longitude,
        building: typeof body.building === "string" ? body.building.slice(0, 60) : null,
        floor: typeof body.floor === "string" ? body.floor.slice(0, 30) : null,
        notes: typeof body.notes === "string" ? body.notes.slice(0, 300) : null,
      }).select("id,label,address_text,latitude,longitude,building,floor,notes").single();
      if (error) return reply(400, { error: "ADDRESS_NOT_SAVED" });
      return reply(201, { address: data });
    }

    if (request.method === "GET" && route.endsWith("/merchant/stores")) {
      const user = await requireUser(client, request);
      const { data, error } = await client.from("stores")
        .select("id,name,slug,vertical,status,is_open,minimum_order_sdg").eq("owner_user_id", user.id).order("name");
      if (error) return reply(503, { error: "MERCHANT_STORES_UNAVAILABLE" });
      return reply(200, { stores: data ?? [] });
    }

    if (request.method === "GET" && route.endsWith("/merchant/orders")) {
      const user = await requireUser(client, request);
      const { data: stores, error: storeError } = await client.from("stores")
        .select("id").eq("owner_user_id", user.id);
      if (storeError) return reply(503, { error: "MERCHANT_STORES_UNAVAILABLE" });
      const ids = (stores ?? []).map((store) => store.id);
      if (!ids.length) return reply(200, { orders: [] });
      const { data, error } = await client.from("orders")
         .select("id,order_number,store_id,store_name_snapshot,status,payment_status,items_subtotal_sdg,delivery_fee_sdg,total_sdg,created_at,order_items(product_name_snapshot,quantity,unit_price_sdg,line_total_sdg),receipts(id,amount_sdg,transaction_reference,verification_status,private_path,created_at)")
        .in("store_id", ids).order("created_at", { ascending: false }).limit(100);
      if (error) return reply(503, { error: "MERCHANT_ORDERS_UNAVAILABLE" });
      const orders = await Promise.all((data ?? []).map(async (order) => ({
        ...order,
        receipts: await Promise.all((order.receipts ?? []).map(async (receipt) => {
          const { data: signed } = await client.storage.from("mishwar-private").createSignedUrl(receipt.private_path, 300);
          const { private_path, ...safeReceipt } = receipt;
          return { ...safeReceipt, preview_url: signed?.signedUrl ?? null };
        })),
      })));
      return reply(200, { orders });
    }

    if (request.method === "POST" && route.endsWith("/courier/device/bind")) {
      await requireUser(client, request);
      const body=await readJson(request);
      if(!body||typeof body.fingerprint_hash!=="string")return reply(400,{error:"INVALID_DEVICE_FINGERPRINT"});
      const {data,error}=await client.rpc("bind_courier_device",{p_fingerprint_hash:body.fingerprint_hash});
      if(error)return reply(403,{error:safeError(error.message)});
      return reply(200,data);
    }

    if (request.method === "GET" && route.endsWith("/courier/profile")) {
      const user = await requireUser(client, request);
      const { data, error } = await client.from("courier_profiles")
        .select("user_id,city_id,vehicle_type,vehicle_plate,approval_status,is_online,last_location_at,payout_method,payout_account_name")
        .eq("user_id", user.id).maybeSingle();
      if (error) return reply(503,{error:"COURIER_PROFILE_UNAVAILABLE"});
      return reply(200,{courier:data});
    }

    if (request.method === "GET" && route.endsWith("/courier/offers")) {
      const user = await requireUser(client, request);
      await client.rpc("expire_dispatch_offers");
      const { data, error } = await client.from("offers")
        .select("id,order_id,status,expires_at,created_at,orders(id,order_number,store_name_snapshot,delivery_fee_sdg,distance_km,delivery_address_snapshot)")
        .eq("courier_user_id", user.id).eq("status", "offered")
        .gt("expires_at", new Date().toISOString()).order("created_at", { ascending: false });
      if (error) return reply(503, { error: "COURIER_OFFERS_UNAVAILABLE" });
      return reply(200, { offers: data ?? [] });
    }

    if (request.method === "POST" && route.endsWith("/courier/availability")) {
      await requireUser(client, request);
      const body = await readJson(request);
      if (!body || typeof body.is_online !== "boolean") return reply(400, { error: "INVALID_AVAILABILITY" });
      const { data, error } = await client.rpc("set_courier_online", { p_online: body.is_online });
      if (error) return reply(403, { error: safeError(error.message) });
      return reply(200, { is_online: data === true });
    }

    if (request.method === "POST" && segments.at(-1) === "respond" && segments.at(-3) === "offers" && segments.at(-4) === "courier") {
      await requireUser(client, request);
      const offerId = segments.at(-2)!;
      const body = await readJson(request);
      if (!body || !["accepted","declined"].includes(String(body.decision))) return reply(400, { error: "INVALID_OFFER_DECISION" });
      const { data, error } = await client.rpc("respond_to_offer", { p_offer_id: offerId, p_decision: body.decision });
      if (error) return reply(409, { error: safeError(error.message) });
      return reply(200, { result: data });
    }

    if (request.method === "GET" && route.endsWith("/courier/earnings")) {
      const user = await requireUser(client, request);
      const [orders, payouts] = await Promise.all([
        client.from("orders").select("id,order_number,courier_share_sdg,tip_sdg,created_at").eq("courier_user_id",user.id).eq("status","DELIVERED").order("created_at",{ascending:false}).limit(100),
        client.from("payouts").select("id,amount_sdg,status,period_start,period_end,transfer_reference,sent_at").eq("courier_user_id",user.id).order("created_at",{ascending:false}).limit(50),
      ]);
      if (orders.error || payouts.error) return reply(503, { error: "EARNINGS_UNAVAILABLE" });
      const earned=(orders.data||[]).reduce((sum,o)=>sum+Number(o.courier_share_sdg||0)+Number(o.tip_sdg||0),0);
      const paid=(payouts.data||[]).filter(p=>p.status==="sent").reduce((sum,p)=>sum+Number(p.amount_sdg||0),0);
      return reply(200,{earned_sdg:earned,paid_sdg:paid,unpaid_sdg:Math.max(0,earned-paid),orders:orders.data||[],payouts:payouts.data||[]});
    }

    if (request.method === "POST" && route.endsWith("/courier/emergency")) {
      await requireUser(client, request);
      const body = await readJson(request);
      if (!body || typeof body.reason !== "string") return reply(400, { error: "INCIDENT_REASON_REQUIRED" });
      const { data, error } = await client.rpc("record_courier_emergency", {
        p_reason: body.reason.slice(0,500),
        p_order_id: typeof body.order_id === "string" ? body.order_id : null,
        p_latitude: typeof body.latitude === "number" ? body.latitude : null,
        p_longitude: typeof body.longitude === "number" ? body.longitude : null,
      });
      if (error) return reply(403, { error: safeError(error.message) });
      return reply(201, { incident_id: data, queued_for_admin: true });
    }

    if (request.method === "POST" && route.endsWith("/courier/location")) {
      const user = await requireUser(client, request);
      const body = await readJson(request);
      if (!body || typeof body.latitude !== "number" || typeof body.longitude !== "number" ||
          Math.abs(body.latitude) > 90 || Math.abs(body.longitude) > 180) {
        return reply(400, { error: "INVALID_LOCATION" });
      }
      const { error } = await client.from("courier_locations").insert({
        courier_user_id: user.id, latitude: body.latitude, longitude: body.longitude,
        accuracy_m: typeof body.accuracy_m === "number" && body.accuracy_m >= 0 ? body.accuracy_m : null,
      });
      if (error) return reply(403, { error: "LOCATION_NOT_ACCEPTED" });
      return reply(201, { accepted: true, recorded_at: new Date().toISOString() });
    }

    if (request.method === "GET" && segments.length === 4 && segments.at(-1) === "orders") {
      await requireUser(client, request);
      const { data, error } = await client.from("orders")
        .select("id,order_number,store_id,order_type,status,payment_status,items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,payment_details_snapshot,created_at,order_items(product_name_snapshot,quantity,unit_price_sdg,line_total_sdg),receipts(id,amount_sdg,transaction_reference,verification_status,created_at)")
        .order("created_at", { ascending: false }).limit(50);
      if (error) return reply(503, { error: "ORDERS_UNAVAILABLE" });
      return reply(200, { orders: data ?? [] });
    }

    if (request.method === "GET" && route.endsWith("/admin/overview")) {
      await requireUser(client, request);
      await client.rpc("expire_dispatch_offers");
      const [orders,stores,couriers,incidents,alerts] = await Promise.all([
        client.from("orders").select("id",{count:"exact",head:true}),
        client.from("stores").select("id",{count:"exact",head:true}),
        client.from("courier_profiles").select("user_id",{count:"exact",head:true}).eq("is_online",true),
        client.from("incidents").select("id",{count:"exact",head:true}).eq("status","open"),
        client.from("admin_alerts").select("id",{count:"exact",head:true}).eq("status","open"),
      ]);
      return reply(200,{orders:orders.count??0,stores:stores.count??0,online_couriers:couriers.count??0,open_incidents:incidents.count??0,dispatch_alerts:alerts.count??0});
    }

    if (request.method === "GET" && route.endsWith("/admin/couriers")) {
      await requireUser(client, request);
      const { data, error } = await client.from("courier_profiles")
        .select("user_id,city_id,vehicle_type,vehicle_plate,approval_status,is_online,last_location_at,profiles!inner(display_name,phone_e164,status)")
        .order("is_online",{ascending:false});
      if (error) return reply(503,{error:"COURIERS_UNAVAILABLE"});
      return reply(200,{couriers:data||[]});
    }

    if (request.method === "GET" && route.endsWith("/admin/orders/ready")) {
      await requireUser(client, request);
      await client.rpc("expire_dispatch_offers");
      const { data, error } = await client.from("orders")
        .select("id,order_number,store_name_snapshot,delivery_address_snapshot,delivery_fee_sdg,status,payment_status,city_id")
        .eq("status","READY").is("courier_user_id",null).order("created_at",{ascending:true}).limit(100);
      if (error) return reply(503,{error:"READY_ORDERS_UNAVAILABLE"});
      return reply(200,{orders:data||[]});
    }

    if (request.method === "GET" && route.endsWith("/admin/device-requests")) {
      await requireUser(client, request);
      const {data,error}=await client.from("courier_device_requests").select("id,courier_user_id,device_fingerprint_hash,status,requested_at,courier_profiles!inner(city_id,profiles!inner(display_name,phone_e164))").eq("status","pending").order("requested_at",{ascending:true});
      if(error)return reply(503,{error:"DEVICE_REQUESTS_UNAVAILABLE"});
      return reply(200,{requests:data||[]});
    }

    if (request.method === "GET" && route.endsWith("/admin/payment-profiles")) {
      await requireUser(client, request);
      const { data, error } = await client.from("store_payment_profiles")
        .select("store_id,bank_name,account_name,account_number,transfer_instructions,is_verified,updated_at,stores!inner(name,slug,status)")
        .eq("is_verified",false).order("updated_at",{ascending:true});
      if (error) return reply(503,{error:"PAYMENT_PROFILES_UNAVAILABLE"});
      return reply(200,{payment_profiles:data||[]});
    }

    if (request.method === "GET" && route.endsWith("/admin/alerts")) {
      await requireUser(client, request);
      const {data,error}=await client.from("admin_alerts").select("id,order_id,alert_type,message,status,created_at").eq("status","open").order("created_at",{ascending:false});
      if(error)return reply(503,{error:"ADMIN_ALERTS_UNAVAILABLE"});
      return reply(200,{alerts:data||[]});
    }

    if (request.method === "GET" && route.endsWith("/admin/incidents")) {
      await requireUser(client, request);
      const { data, error } = await client.from("incidents")
        .select("id,user_id,order_id,reason,latitude,longitude,status,created_at,profiles!inner(display_name,phone_e164)")
        .eq("status","open").order("created_at",{ascending:false});
      if (error) return reply(503,{error:"INCIDENTS_UNAVAILABLE"});
      return reply(200,{incidents:data||[]});
    }

    if (request.method === "POST" && segments.at(-1) === "approve-device" && segments.at(-3) === "couriers" && segments.at(-4) === "admin") {
      await requireUser(client, request);
      const courierId=segments.at(-2)!;
      const body=await readJson(request);
      if(!body||typeof body.request_id!=="string")return reply(400,{error:"INVALID_DEVICE_APPROVAL"});
      const {data,error}=await client.rpc("approve_courier_device",{p_request_id:body.request_id});
      if(error)return reply(403,{error:safeError(error.message)});
      if(data?.courier_user_id!==courierId)return reply(409,{error:"DEVICE_REQUEST_COURIER_MISMATCH"});
      return reply(200,data);
    }

    if (request.method === "POST" && segments.at(-1) === "dispatch" && segments.at(-3) === "orders" && segments.at(-4) === "admin") {
      await requireUser(client, request);
      const orderId=segments.at(-2)!;
      const {data,error}=await client.rpc("dispatch_next_courier",{p_order_id:orderId});
      if(error)return reply(403,{error:safeError(error.message)});
      return reply(200,{offer:data,queued:data!==null});
    }

    if (request.method === "GET" && route.endsWith("/me")) {
      const user = await requireUser(client, request);
      const { data: profile, error } = await client.from("profiles")
        .select("id,role,status,display_name,phone_e164,preferred_language")
        .eq("id", user.id).maybeSingle();
      if (error) return reply(503, { error: "PROFILE_UNAVAILABLE" });
      return reply(200, { profile });
    }

    if (request.method === "GET" && segments.length === 5 && segments.at(-2) === "orders") {
      const user = await requireUser(client, request);
      const orderId = segments.at(-1)!;
      const { data, error } = await client.from("orders")
         .select("id,order_number,store_id,store_name_snapshot,delivery_address_snapshot,order_type,status,payment_status,payment_details_snapshot,items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,courier_percent,courier_share_sdg,platform_share_sdg,distance_km,created_at,updated_at,order_items(id,product_name_snapshot,quantity,unit_price_sdg,line_total_sdg),receipts(id,amount_sdg,transaction_reference,verification_status,created_at)")
        .eq("id", orderId).maybeSingle();
      if (error) return reply(503, { error: "ORDER_UNAVAILABLE" });
      if (!data) return reply(404, { error: "ORDER_NOT_FOUND" });
      return reply(200, { order: data, viewer_id: user.id });
    }

    if (request.method === "POST" && segments.at(-1) === "receipt" && segments.at(-3) === "orders") {
      const user = await requireUser(client, request);
      const orderId = segments.at(-2)!;
      const form = await request.formData();
      const file = form.get("file");
      const amount = Number(form.get("amount_sdg"));
      const reference = String(form.get("transaction_reference") ?? "").trim();
      if (!(file instanceof File) || file.size < 1 || file.size > 10 * 1024 * 1024 ||
          !["image/jpeg","image/png","image/webp","application/pdf"].includes(file.type) ||
          !Number.isSafeInteger(amount) || amount <= 0 || reference.length < 3 || reference.length > 120) {
        return reply(400, { error: "INVALID_RECEIPT_UPLOAD" });
      }
      const extension = ({ "image/jpeg":"jpg", "image/png":"png", "image/webp":"webp", "application/pdf":"pdf" } as Record<string,string>)[file.type];
      const digest = await crypto.subtle.digest("SHA-256", await file.arrayBuffer());
      const hash = Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2,"0")).join("");
      const path = user.id + "/" + orderId + "/" + crypto.randomUUID() + "." + extension;
      const { error: uploadError } = await client.storage.from("mishwar-private")
        .upload(path, file, { contentType: file.type, upsert: false });
      if (uploadError) return reply(400, { error: "RECEIPT_UPLOAD_FAILED" });
      const { data, error } = await client.rpc("register_receipt", {
        p_order_id: orderId, p_private_path: path, p_sha256_hash: hash,
        p_transaction_reference: reference, p_amount_sdg: amount,
      });
      if (error || data?.accepted !== true) {
        await client.storage.from("mishwar-private").remove([path]);
        if (data?.reason === "DUPLICATE_RECEIPT") return reply(409, { error: "DUPLICATE_RECEIPT", blocked: data.blocked });
        return reply(400, { error: error ? safeError(error.message) : "RECEIPT_NOT_ACCEPTED" });
      }
      return reply(201, { receipt: data });
    }

    if (request.method === "POST" && segments.at(-1) === "orders") {
      await requireUser(client, request);
      const body = await readJson(request);
      if (!body || typeof body.store_id !== "string" || typeof body.address_id !== "string" ||
          !Array.isArray(body.items) || typeof body.idempotency_key !== "string") {
        return reply(400, { error: "INVALID_ORDER_REQUEST" });
      }
      const tip = body.tip_sdg === undefined ? 0 : body.tip_sdg;
      if (!Number.isSafeInteger(tip) || (tip as number) < 0) return reply(400, { error: "INVALID_TIP" });
      const { data, error } = await client.rpc("create_store_order", {
        p_store_id: body.store_id,
        p_address_id: body.address_id,
        p_items: body.items,
        p_tip_sdg: tip,
        p_idempotency_key: body.idempotency_key,
      });
      if (error) return reply(400, { error: safeError(error.message) });
      return reply(data?.replayed ? 200 : 201, { order: data });
    }

    if (request.method === "POST" && segments.at(-1) === "verify-payment" && segments.at(-3) === "orders" && segments.at(-4) === "merchant") {
      await requireUser(client, request);
      const orderId = segments.at(-2)!;
      const body = await readJson(request);
      if (!body || typeof body.receipt_id !== "string" || !["verified","rejected"].includes(String(body.decision))) {
        return reply(400, { error: "INVALID_PAYMENT_DECISION" });
      }
      const { data, error } = await client.rpc("verify_order_payment", {
        p_order_id: orderId, p_receipt_id: body.receipt_id,
        p_decision: body.decision, p_reason: typeof body.reason === "string" ? body.reason.slice(0,300) : null,
      });
      if (error) return reply(403, { error: safeError(error.message) });
      return reply(200, { order: data });
    }

    if (request.method === "GET" && segments.at(-3) === "stores" && segments.at(-1) === "payment-profile" && segments.at(-4) === "merchant") {
      await requireUser(client, request);
      const storeId = segments.at(-2)!;
      const { data, error } = await client.from("store_payment_profiles")
        .select("store_id,bank_name,account_name,account_number,transfer_instructions,is_verified,verified_at,updated_at")
        .eq("store_id", storeId).maybeSingle();
      if (error) return reply(503, { error: "PAYMENT_PROFILE_UNAVAILABLE" });
      return reply(200, { payment_profile: data });
    }

    if (request.method === "POST" && segments.at(-3) === "stores" && segments.at(-1) === "payment-profile" && segments.at(-4) === "merchant") {
      await requireUser(client, request);
      const storeId = segments.at(-2)!;
      const body = await readJson(request);
      if (!body || typeof body.bank_name !== "string" || typeof body.account_name !== "string" || typeof body.account_number !== "string") {
        return reply(400, { error: "INVALID_PAYMENT_PROFILE" });
      }
      const { data, error } = await client.from("store_payment_profiles").upsert({
        store_id: storeId, bank_name: body.bank_name.trim(), account_name: body.account_name.trim(),
        account_number: body.account_number.trim(),
        transfer_instructions: typeof body.transfer_instructions === "string" ? body.transfer_instructions.slice(0,500) : null,
      }, { onConflict: "store_id" }).select("store_id,bank_name,account_name,account_number,transfer_instructions,is_verified,verified_at").single();
      if (error) return reply(400, { error: "PAYMENT_PROFILE_NOT_SAVED" });
      return reply(200, { payment_profile: data });
    }

    if (request.method === "POST" && segments.at(-1) === "verify-payment-profile" && segments.at(-3) === "stores" && segments.at(-4) === "admin") {
      await requireUser(client, request);
      const storeId = segments.at(-2)!;
      const { data, error } = await client.rpc("verify_store_payment_profile", { p_store_id: storeId });
      if (error) return reply(403, { error: safeError(error.message) });
      return reply(200, { verified: data === true });
    }

    if (request.method === "POST" && segments.at(-1) === "transition" && segments.length >= 4) {
      await requireUser(client, request);
      const orderId = segments.at(-2)!;
      const body = await readJson(request);
      if (!body || typeof body.expected_status !== "string" || typeof body.next_status !== "string") {
        return reply(400, { error: "INVALID_TRANSITION_REQUEST" });
      }
      const { data, error } = await client.rpc("transition_order", {
        p_order_id: orderId,
        p_expected_status: body.expected_status,
        p_next_status: body.next_status,
        p_reason: typeof body.reason === "string" ? body.reason.slice(0, 500) : null,
      });
      if (error) return reply(409, { error: safeError(error.message) });
      return reply(200, { order: data });
    }

    if (request.method === "POST" && segments.at(-1) === "handover" && segments.length >= 4) {
      await requireUser(client, request);
      const orderId = segments.at(-2)!;
      const body = await readJson(request);
      if (!body || typeof body.code !== "string") return reply(400, { error: "INVALID_HANDOVER_CODE" });
      const { data, error } = await client.rpc("verify_order_handover", {
        p_order_id: orderId,
        p_code: body.code,
      });
      if (error) return reply(403, { error: safeError(error.message) });
      if (data !== true) return reply(400, { error: "INVALID_HANDOVER_CODE" });
      return reply(200, { verified: true });
    }

    return reply(404, { error: "NOT_FOUND" });
  } catch (error) {
    const message = error instanceof Error ? error.message : "REQUEST_FAILED";
    if (message === "BODY_TOO_LARGE") return reply(413, { error: message });
    if (message === "INVALID_BODY" || message.startsWith("Unexpected")) return reply(400, { error: "INVALID_BODY" });
    if (message === "AUTH_REQUIRED" || message === "INVALID_SESSION") return reply(401, { error: message });
    return reply(400, { error: safeError(message) });
  }
});
