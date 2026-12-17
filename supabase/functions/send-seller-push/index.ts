import { createClient } from "npm:@supabase/supabase-js@2";

type FirebaseServiceAccount = {
  project_id: string;
  client_email: string;
  private_key: string;
};

type PushTokenRow = {
  id: string;
  fcm_token: string;
};

const corsHeaders = {
  "Content-Type": "application/json",
};

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: corsHeaders,
  });
}

function constantTimeEquals(left: string, right: string): boolean {
  if (left.length !== right.length) return false;
  let difference = 0;
  for (let index = 0; index < left.length; index += 1) {
    difference |= left.charCodeAt(index) ^ right.charCodeAt(index);
  }
  return difference === 0;
}

function base64Url(value: string | Uint8Array): string {
  const bytes = typeof value === "string"
    ? new TextEncoder().encode(value)
    : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

async function getGoogleAccessToken(
  serviceAccount: FirebaseServiceAccount,
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64Url(JSON.stringify({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsignedJwt = header + "." + claim;

  const pem = serviceAccount.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s/g, "");
  const keyBytes = Uint8Array.from(atob(pem), (character) =>
    character.charCodeAt(0)
  );
  const privateKey = await crypto.subtle.importKey(
    "pkcs8",
    keyBytes,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      privateKey,
      new TextEncoder().encode(unsignedJwt),
    ),
  );
  const assertion = unsignedJwt + "." + base64Url(signature);
  const form = new URLSearchParams({
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    assertion,
  });

  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: form,
  });
  const result = await response.json();
  if (!response.ok || typeof result.access_token !== "string") {
    throw new Error("Google OAuth token exchange failed");
  }
  return result.access_token;
}

function getSupabaseServiceKey(): string | null {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;

  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    return typeof keys.default === "string" ? keys.default : null;
  } catch {
    return null;
  }
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = getSupabaseServiceKey();
  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Supabase server credentials are unavailable" }, 500);
  }

  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: secrets, error: secretsError } = await admin.rpc(
    "internal_get_seller_push_secrets",
  );
  if (secretsError || !secrets) {
    console.error("Could not load QAMVIO push secrets from Vault");
    return jsonResponse({ error: "Push service is not configured" }, 503);
  }

  const expectedSecret = String(secrets.webhook_secret ?? "");
  const suppliedSecret = request.headers.get("x-qamvio-push-secret") ?? "";
  if (
    expectedSecret.length < 32 ||
    !constantTimeEquals(suppliedSecret, expectedSecret)
  ) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  let payload: Record<string, unknown>;
  try {
    payload = await request.json();
  } catch {
    return jsonResponse({ error: "Invalid JSON payload" }, 400);
  }

  const record = payload.record as Record<string, unknown> | undefined;
  if (
    payload.type !== "INSERT" ||
    payload.table !== "notifications" ||
    payload.schema !== "public" ||
    !record ||
    record.title !== "New order received" ||
    typeof record.user_id !== "string" ||
    typeof record.id !== "string"
  ) {
    return jsonResponse({ ok: true, ignored: true });
  }

  const serviceAccountJson = secrets.firebase_service_account_json;
  if (typeof serviceAccountJson !== "string" || serviceAccountJson.length === 0) {
    console.error("Firebase service account has not yet been added to Supabase Vault");
    return jsonResponse({ error: "Firebase service account is not configured yet" }, 503);
  }

  let serviceAccount: FirebaseServiceAccount;
  try {
    serviceAccount = JSON.parse(serviceAccountJson);
  } catch {
    return jsonResponse({ error: "Firebase service account JSON is invalid" }, 500);
  }

  if (
    serviceAccount.project_id !== "qamvio" ||
    !serviceAccount.client_email ||
    !serviceAccount.private_key
  ) {
    return jsonResponse({ error: "Firebase service account does not match QAMVIO" }, 500);
  }

  const { data: tokenRows, error: tokenError } = await admin
    .from("seller_push_tokens")
    .select("id,fcm_token")
    .eq("user_id", record.user_id);

  if (tokenError) {
    console.error("Could not load seller push tokens");
    return jsonResponse({ error: "Could not load seller push tokens" }, 500);
  }

  const tokens = (tokenRows ?? []) as PushTokenRow[];
  if (tokens.length === 0) {
    return jsonResponse({ ok: true, sent: 0, message: "No registered seller devices" });
  }

  let accessToken: string;
  try {
    accessToken = await getGoogleAccessToken(serviceAccount);
  } catch (error) {
    console.error("Could not obtain Firebase access token", error);
    return jsonResponse({ error: "Firebase authentication failed" }, 502);
  }

  const bodyText = String(record.body ?? "");
  const orderMatch = bodyText.match(/QM-[A-Z0-9]+/);
  const orderNumber = orderMatch?.[0] ?? "";

  const results = await Promise.all(tokens.map(async (tokenRow) => {
    const response = await fetch(
      "https://fcm.googleapis.com/v1/projects/" +
        encodeURIComponent(serviceAccount.project_id) +
        "/messages:send",
      {
        method: "POST",
        headers: {
          "Authorization": "Bearer " + accessToken,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token: tokenRow.fcm_token,
            notification: {
              title: "نوی فرمایش راغی",
              body: orderNumber
                ? "یو نوی فرمایش ثبت شو. د فرمایش شمېره: " + orderNumber
                : "تاسو ته یو نوی فرمایش راغلی دی.",
            },
            data: {
              type: "new_order",
              title: "نوی فرمایش راغی",
              body: orderNumber
                ? "یو نوی فرمایش ثبت شو. د فرمایش شمېره: " + orderNumber
                : "تاسو ته یو نوی فرمایش راغلی دی.",
              notification_id: String(record.id),
              user_id: String(record.user_id),
              order_no: orderNumber,
            },
            android: {
              priority: "HIGH",
              notification: {
                sound: "default",
                channel_id: "qamvio_seller_orders",
              },
            },
          },
        }),
      },
    );

    const responseText = await response.text();
    let responseJson: Record<string, unknown> = {};
    try {
      responseJson = JSON.parse(responseText);
    } catch {
      // Keep the response body out of logs because it may contain provider details.
    }

    if (response.ok) return { ok: true };

    if (
      response.status === 404 ||
      responseText.includes("UNREGISTERED")
    ) {
      await admin.from("seller_push_tokens").delete().eq("id", tokenRow.id);
    }

    console.error("Firebase rejected a seller push message", response.status);
    return { ok: false, status: response.status, providerError: responseJson.error ? true : false };
  }));

  const sent = results.filter((result) => result.ok).length;
  const failed = results.length - sent;
  return jsonResponse({ ok: failed === 0, sent, failed, devices: results.length });
});
