import { createClient } from "npm:@supabase/supabase-js@2.57.4";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "GET" && req.method !== "POST") {
    return reply(405, { error: "method_not_allowed" });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) return reply(401, { error: "authentication_required" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return reply(503, { error: "backend_not_configured" });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: { user }, error: userError } = await admin.auth.getUser(match[1]);
  if (userError || !user) return reply(401, { error: "invalid_session" });

  const { data, error } = await admin.rpc("get_play_subscription_entitlement", {
    p_user_id: user.id,
  });
  if (error) return reply(503, { error: "subscription_status_unavailable" });

  const row = Array.isArray(data) ? data[0] : null;
  if (!row) {
    return reply(200, {
      active: false,
      subscriptionState: "NONE",
      expiryTime: null,
      autoRenewEnabled: null,
    });
  }

  const expiry = typeof row.expiry_time === "string" ? Date.parse(row.expiry_time) : NaN;
  const state = typeof row.subscription_state === "string" ? row.subscription_state : "UNKNOWN";
  const stateAllowsAccess = state === "ACTIVE" || state === "IN_GRACE_PERIOD" || state === "CANCELED";
  const active = stateAllowsAccess && Number.isFinite(expiry) && expiry > Date.now();

  return reply(200, {
    active,
    subscriptionState: state,
    expiryTime: row.expiry_time ?? null,
    autoRenewEnabled: typeof row.auto_renew_enabled === "boolean" ? row.auto_renew_enabled : null,
  });
});
