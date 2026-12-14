import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
};

function reply(status: number, body: unknown) {
  return new Response(JSON.stringify(body), { status, headers: cors });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "GET") return reply(405, { error: "METHOD_NOT_ALLOWED" });

  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key) return reply(503, { error: "BACKEND_NOT_CONFIGURED" });

  const authorization = request.headers.get("Authorization") ?? "";
  const token = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  const client = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: token ? { headers: { Authorization: `Bearer ${token}` } } : {},
  });

  const route = new URL(request.url).pathname.replace(/\/$/, "");
  if (route.endsWith("/health")) {
    const { error } = await client.from("cities").select("id", { head: true, count: "exact" }).limit(1);
    if (error) return reply(503, { status: "degraded", database: "unavailable" });
    return reply(200, { status: "ok", database: "connected" });
  }

  if (route.endsWith("/catalog/cities")) {
    const { data, error } = await client.from("cities").select("id,name_ar,name_en,slug").eq("is_active", true).order("name_ar");
    if (error) return reply(503, { error: "CITIES_UNAVAILABLE" });
    return reply(200, { cities: data ?? [] });
  }

  if (route.endsWith("/catalog/stores")) {
    const params = new URL(request.url).searchParams;
    let query = client.from("stores")
      .select("id,city_id,vertical,name,slug,description,address_text,latitude,longitude,logo_path,cover_path,is_verified,minimum_order_sdg")
      .eq("status", "approved")
      .eq("is_open", true)
      .eq("is_demo", false)
      .order("name");
    const cityId = params.get("city_id");
    const vertical = params.get("vertical");
    if (cityId) query = query.eq("city_id", cityId);
    if (vertical && ["restaurant", "pharmacy", "supermarket"].includes(vertical)) query = query.eq("vertical", vertical);
    const { data, error } = await query;
    if (error) return reply(503, { error: "CATALOG_UNAVAILABLE" });
    return reply(200, { stores: data ?? [] });
  }

  if (route.endsWith("/me")) {
    if (!token) return reply(401, { error: "AUTH_REQUIRED" });
    const { data: authData, error: authError } = await client.auth.getUser(token);
    if (authError || !authData.user) return reply(401, { error: "INVALID_SESSION" });
    const { data: profile, error } = await client.from("profiles")
      .select("id,role,status,display_name,phone_e164,preferred_language")
      .eq("id", authData.user.id)
      .maybeSingle();
    if (error) return reply(503, { error: "PROFILE_UNAVAILABLE" });
    return reply(200, { profile });
  }

  return reply(404, { error: "NOT_FOUND" });
});
