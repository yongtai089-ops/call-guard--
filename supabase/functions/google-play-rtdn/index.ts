import { createClient } from "npm:@supabase/supabase-js@2.57.4";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";

type ServiceAccount = {
  client_email: string;
  private_key: string;
  token_uri?: string;
};

const googleJwks = createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));

function response(status: number, body = "") {
  // Fetch forbids a response body for 204/304; Pub/Sub requires a clean 204 ack.
  return new Response(status === 204 || status === 304 ? null : body, {
    status,
    headers: { "Content-Type": "text/plain" },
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
  const tokenResponse = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!tokenResponse.ok) throw new Error("google_oauth_failed");
  const tokenData = await tokenResponse.json();
  if (typeof tokenData.access_token !== "string") throw new Error("google_oauth_invalid_response");
  return tokenData.access_token;
}

async function fetchSubscription(accessToken: string, packageName: string, purchaseToken: string) {
  const url =
    `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`;
  const result = await fetch(url, {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  const data = await result.json().catch(() => ({}));
  if (!result.ok) throw new Error("google_subscription_lookup_failed");
  return data as Record<string, any>;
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
  if (req.method !== "POST") return response(405, "method_not_allowed");

  const audience = Deno.env.get("GOOGLE_PLAY_PUBSUB_AUDIENCE");
  const expectedEmail = Deno.env.get("GOOGLE_PLAY_PUBSUB_SERVICE_ACCOUNT_EMAIL");
  const packageName = Deno.env.get("GOOGLE_PLAY_PACKAGE_NAME");
  const expectedProductId = Deno.env.get("GOOGLE_PLAY_SUBSCRIPTION_PRODUCT_ID");
  const serviceAccountJson = Deno.env.get("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!audience || !expectedEmail || !packageName || !expectedProductId ||
      !serviceAccountJson || !supabaseUrl || !serviceRoleKey) {
    return response(503, "billing_webhook_not_configured");
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.match(/^Bearer\s+(.+)$/i)?.[1];
  if (!bearer) return response(401, "missing_google_oidc_token");

  try {
    const { payload } = await jwtVerify(bearer, googleJwks, {
      issuer: ["https://accounts.google.com", "accounts.google.com"],
      audience,
    });
    if (payload.email !== expectedEmail || payload.email_verified !== true) {
      return response(403, "untrusted_pubsub_identity");
    }
  } catch {
    return response(401, "invalid_google_oidc_token");
  }

  let envelope: Record<string, any>;
  try {
    const raw = await req.text();
    if (raw.length > 128_000) return response(413, "request_too_large");
    envelope = JSON.parse(raw);
  } catch {
    return response(400, "invalid_pubsub_envelope");
  }

  const message = envelope.message;
  const messageId = typeof message?.messageId === "string" ? message.messageId : "";
  const encodedData = typeof message?.data === "string" ? message.data : "";
  if (!messageId || messageId.length > 256 || !encodedData || encodedData.length > 100_000) {
    return response(400, "invalid_pubsub_message");
  }

  let event: Record<string, any>;
  try {
    event = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(encodedData), c => c.charCodeAt(0))));
  } catch {
    return response(400, "invalid_rtdn_payload");
  }
  if (event.packageName !== packageName) return response(400, "package_name_mismatch");

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: claim, error: claimError } = await admin.rpc("claim_play_rtdn_event", {
    p_message_id: messageId,
  });
  if (claimError) return response(503, "event_claim_failed");
  if (claim === "processed") return response(204);
  if (claim !== "claimed") return response(503, "event_already_processing");

  const finish = async (status: "processed" | "failed", result: string) => {
    const { error } = await admin.rpc("set_play_rtdn_event_result", {
      p_message_id: messageId,
      p_status: status,
      p_processing_result: result,
    });
    if (error) throw new Error("rtdn_event_result_update_failed");
  };

  try {
    if (event.testNotification) {
      await finish("processed", "test_notification");
      return response(204);
    }

    const voided = event.voidedPurchaseNotification;
    if (voided) {
      const voidedToken = typeof voided.purchaseToken === "string" ? voided.purchaseToken : "";
      if (!voidedToken || voidedToken.length > 4096) {
        await finish("failed", "invalid_voided_purchase_notification");
        return response(204);
      }
      const voidedHash = await sha256(voidedToken);
      const { data: voidedOwners, error: voidedOwnerError } = await admin.rpc("get_play_subscription_by_token_hash", {
        p_purchase_token_hash: voidedHash,
      });
      if (voidedOwnerError) throw new Error("voided_subscription_owner_lookup_failed");
      const voidedOwner = Array.isArray(voidedOwners) ? voidedOwners[0] : null;
      if (!voidedOwner?.user_id || voidedOwner.product_id !== expectedProductId) {
        throw new Error("voided_subscription_owner_not_yet_registered");
      }
      const { error: revokeError } = await admin.rpc("upsert_play_subscription_entitlement", {
        p_user_id: voidedOwner.user_id,
        p_product_id: expectedProductId,
        p_purchase_token_hash: voidedHash,
        p_subscription_state: "REVOKED",
        p_expiry_time: new Date().toISOString(),
        p_auto_renew_enabled: false,
      });
      if (revokeError) throw new Error("voided_subscription_revoke_failed");
      await finish("processed", "voided_purchase_revoked");
      return response(204);
    }

    const notification = event.subscriptionNotification;
    if (!notification) {
      await finish("processed", "unsupported_notification_type");
      return response(204);
    }

    const purchaseToken = typeof notification.purchaseToken === "string" ? notification.purchaseToken : "";
    const subscriptionId = typeof notification.subscriptionId === "string" ? notification.subscriptionId : "";
    if (!purchaseToken || purchaseToken.length > 4096 || subscriptionId !== expectedProductId) {
      await finish("failed", "invalid_subscription_notification");
      return response(204);
    }

    const tokenHash = await sha256(purchaseToken);
    const { data: owners, error: ownerError } = await admin.rpc("get_play_subscription_by_token_hash", {
      p_purchase_token_hash: tokenHash,
    });
    if (ownerError) throw new Error("subscription_owner_lookup_failed");
    const owner = Array.isArray(owners) ? owners[0] : null;
    if (!owner?.user_id || owner.product_id !== expectedProductId) {
      throw new Error("subscription_owner_not_yet_registered");
    }

    const account = JSON.parse(serviceAccountJson) as ServiceAccount;
    if (!account.client_email || !account.private_key) throw new Error("google_credentials_invalid");
    const accessToken = await getGoogleAccessToken(account);
    const subscription = await fetchSubscription(accessToken, packageName, purchaseToken);
    const lineItems = Array.isArray(subscription.lineItems) ? subscription.lineItems : [];
    const item = lineItems.find((line: Record<string, any>) => line.productId === expectedProductId);
    if (!item) throw new Error("subscription_line_item_missing");

    const expectedAccountId = await sha256(owner.user_id);
    const linkedAccountId = subscription.externalAccountIdentifiers?.obfuscatedExternalAccountId;
    if (linkedAccountId !== expectedAccountId) {
      await finish("failed", "subscription_account_binding_mismatch");
      return response(204);
    }

    const state = normalizeState(subscription.subscriptionState);
    const expiryTime = typeof item.expiryTime === "string" ? item.expiryTime : null;
    const autoRenewEnabled =
      typeof item.autoRenewingPlan?.autoRenewEnabled === "boolean"
        ? item.autoRenewingPlan.autoRenewEnabled
        : null;

    const { error: saveError } = await admin.rpc("upsert_play_subscription_entitlement", {
      p_user_id: owner.user_id,
      p_product_id: expectedProductId,
      p_purchase_token_hash: tokenHash,
      p_subscription_state: state,
      p_expiry_time: expiryTime,
      p_auto_renew_enabled: autoRenewEnabled,
    });
    if (saveError) throw new Error("subscription_entitlement_update_failed");

    await finish("processed", "subscription_state_refreshed");
    return response(204);
  } catch {
    await finish("failed", "retryable_processing_error");
    return response(500, "rtdn_processing_failed");
  }
});
