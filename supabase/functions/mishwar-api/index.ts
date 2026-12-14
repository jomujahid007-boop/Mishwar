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

    if (request.method === "GET" && route.endsWith("/me")) {
      const user = await requireUser(client, request);
      const { data: profile, error } = await client.from("profiles")
        .select("id,role,status,display_name,phone_e164,preferred_language")
        .eq("id", user.id).maybeSingle();
      if (error) return reply(503, { error: "PROFILE_UNAVAILABLE" });
      return reply(200, { profile });
    }

    if (request.method === "GET" && segments.length >= 3 && segments.at(-2) === "orders") {
      const user = await requireUser(client, request);
      const orderId = segments.at(-1)!;
      const { data, error } = await client.from("orders")
        .select("id,order_number,order_type,status,payment_status,items_subtotal_sdg,delivery_fee_sdg,tip_sdg,total_sdg,courier_percent,courier_share_sdg,platform_share_sdg,distance_km,created_at,updated_at,order_items(id,product_name_snapshot,quantity,unit_price_sdg,line_total_sdg)")
        .eq("id", orderId).maybeSingle();
      if (error) return reply(503, { error: "ORDER_UNAVAILABLE" });
      if (!data) return reply(404, { error: "ORDER_NOT_FOUND" });
      return reply(200, { order: data, viewer_id: user.id });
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
