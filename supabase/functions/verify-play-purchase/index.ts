import { createClient } from "npm:@supabase/supabase-js@2.57.4";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type ServiceAccount = {
  client_email: string;
  private_key: string;
  token_uri?: string;
};

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function encodeJson(value: unknown): string {
  return base64Url(new TextEncoder().encode(JSON.stringify(value)));
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s/g, "");
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index++) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes.buffer;
}

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return toHex(new Uint8Array(digest));
}

async function getGoogleAccessToken(account: ServiceAccount): Promise<string> {
  const tokenUri = account.token_uri || "https://oauth2.googleapis.com/token";
  const now = Math.floor(Date.now() / 1000);
  const unsigned = [
    encodeJson({ alg: "RS256", typ: "JWT" }),
    encodeJson({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/androidpublisher",
      aud: tokenUri,
      iat: now,
      exp: now + 3600,
    }),
  ].join(".");

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const assertion = unsigned + "." + base64Url(new Uint8Array(signature));

  const response = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error("google_oauth_failed");
  const data = await response.json();
  if (typeof data.access_token !== "string") throw new Error("google_oauth_invalid_response");
  return data.access_token;
}

async function googleApi(
  accessToken: string,
  url: string,
  method = "GET",
): Promise<{ ok: boolean; status: number; data: Record<string, any> }> {
  const response = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    ...(method === "POST" ? { body: "{}" } : {}),
  });
  const data = response.status === 204 ? {} : await response.json().catch(() => ({}));
  return { ok: response.ok, status: response.status, data };
}

function normalizeState(value: string | undefined): string {
  switch (value) {
    case "SUBSCRIPTION_STATE_ACTIVE": return "ACTIVE";
    case "SUBSCRIPTION_STATE_CANCELED": return "CANCELED";
    case "SUBSCRIPTION_STATE_IN_GRACE_PERIOD": return "IN_GRACE_PERIOD";
    case "SUBSCRIPTION_STATE_ON_HOLD": return "ON_HOLD";
    case "SUBSCRIPTION_STATE_PAUSED": return "PAUSED";
    case "SUBSCRIPTION_STATE_EXPIRED": return "EXPIRED";
    case "SUBSCRIPTION_STATE_PENDING": return "PENDING";
    case "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED": return "REVOKED";
    default: return "UNKNOWN";
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply(405, { error: "method_not_allowed" });

  const authHeader = req.headers.get("Authorization") ?? "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) return reply(401, { error: "authentication_required" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const packageName = Deno.env.get("GOOGLE_PLAY_PACKAGE_NAME");
  const expectedProductId = Deno.env.get("GOOGLE_PLAY_SUBSCRIPTION_PRODUCT_ID");
  const serviceAccountJson = Deno.env.get("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON");

  if (!supabaseUrl || !serviceRoleKey) {
    return reply(503, { error: "backend_not_configured" });
  }
  if (!packageName || !expectedProductId || !serviceAccountJson) {
    return reply(503, { error: "google_play_billing_not_configured" });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  // The platform also enforces verify_jwt=true. Resolve the identity from the
  // bearer token rather than accepting a user_id from the request body.
  const { data: { user }, error: userError } = await admin.auth.getUser(match[1]);
  if (userError || !user) return reply(401, { error: "invalid_session" });

  let body: Record<string, unknown>;
  try {
    // Enforce the limit on the actual body bytes; Content-Length may be absent
    // or untrusted when requests pass through intermediaries.
    const rawBody = await req.text();
    if (new TextEncoder().encode(rawBody).byteLength > 12000) {
      return reply(413, { error: "request_too_large" });
    }
    const parsed: unknown = JSON.parse(rawBody);
    if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed)) {
      return reply(400, { error: "invalid_json" });
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return reply(400, { error: "invalid_json" });
  }

  const purchaseToken = typeof body.purchaseToken === "string" ? body.purchaseToken : "";
  const productId = typeof body.productId === "string" ? body.productId : "";
  if (productId !== expectedProductId || purchaseToken.length < 20 || purchaseToken.length > 4096) {
    return reply(400, { error: "invalid_purchase_payload" });
  }

  try {
    const account = JSON.parse(serviceAccountJson) as ServiceAccount;
    if (!account.client_email || !account.private_key) {
      return reply(503, { error: "google_play_credentials_invalid" });
    }
    const accessToken = await getGoogleAccessToken(account);
    const encodedPackage = encodeURIComponent(packageName);
    const encodedToken = encodeURIComponent(purchaseToken);
    const purchaseUrl =
      `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodedPackage}/purchases/subscriptionsv2/tokens/${encodedToken}`;
    const verified = await googleApi(accessToken, purchaseUrl);
    if (!verified.ok) {
      return reply(verified.status === 404 ? 400 : 502, { error: "google_purchase_verification_failed" });
    }

    const subscription = verified.data;
    const lineItems = Array.isArray(subscription.lineItems) ? subscription.lineItems : [];
    const item = lineItems.find((line: Record<string, any>) => line.productId === expectedProductId);
    if (!item) return reply(400, { error: "subscription_product_mismatch" });

    const expectedAccountId = await sha256(user.id);
    const linkedAccountId = subscription.externalAccountIdentifiers?.obfuscatedExternalAccountId;
    if (linkedAccountId !== expectedAccountId) {
      return reply(403, { error: "purchase_account_mismatch" });
    }

    const state = normalizeState(subscription.subscriptionState);
    const expiryTime = typeof item.expiryTime === "string" ? item.expiryTime : null;
    const expiryMillis = expiryTime ? Date.parse(expiryTime) : NaN;
    const activeState = state === "ACTIVE" || state === "IN_GRACE_PERIOD" || state === "CANCELED";
    const isActive = activeState && Number.isFinite(expiryMillis) && expiryMillis > Date.now();
    const autoRenewEnabled =
      typeof item.autoRenewingPlan?.autoRenewEnabled === "boolean"
        ? item.autoRenewingPlan.autoRenewEnabled
        : null;

    // Only acknowledge a verified entitlement-bearing purchase. Pending
    // payment states must remain pending until Google reports an active state.
    if (isActive && subscription.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING") {
      const acknowledgeUrl =
        `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodedPackage}/purchases/subscriptions/${encodeURIComponent(expectedProductId)}/tokens/${encodedToken}:acknowledge`;
      const acknowledged = await googleApi(accessToken, acknowledgeUrl, "POST");
      if (!acknowledged.ok) return reply(502, { error: "google_purchase_acknowledgement_failed" });
    }

    const tokenHash = await sha256(purchaseToken);
    const { error: saveError } = await admin.rpc("upsert_play_subscription_entitlement", {
      p_user_id: user.id,
      p_product_id: expectedProductId,
      p_purchase_token_hash: tokenHash,
      p_subscription_state: state,
      p_expiry_time: expiryTime,
      p_auto_renew_enabled: autoRenewEnabled,
    });
    if (saveError) {
      // A unique-token conflict means the token is already associated with a
      // different Call Guard account. Do not transfer the entitlement.
      return reply(409, { error: "purchase_already_linked_or_not_saved" });
    }

    return reply(200, {
      verified: true,
      active: isActive,
      subscriptionState: state,
      expiryTime,
      autoRenewEnabled,
    });
  } catch {
    // Never log or return the purchase token, service-account JSON, or Google errors.
    return reply(502, { error: "purchase_verification_unavailable" });
  }
});
