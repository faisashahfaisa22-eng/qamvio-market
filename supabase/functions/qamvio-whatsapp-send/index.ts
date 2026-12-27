import { createClient } from "npm:@supabase/supabase-js@2";

type OutboxRow = {
  id: string;
  order_id: string;
  recipient_user_id: string;
  event_type: "order_placed" | "order_status";
  status_value: string;
  delivery_state: string;
  attempts: number;
};

const headers = { "Content-Type": "application/json" };

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers });
}

function constantTimeEquals(a: string, b: string): boolean {
  if (a.length !== b.length || a.length === 0) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function getServiceKey(): string | null {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    return typeof keys.default === "string" ? keys.default : null;
  } catch {
    return null;
  }
}

const statusLabels: Record<string, Record<string, string>> = {
  ps: {
    placed: "ثبت شو", accepted: "ومنل شو", preparing: "چمتو کېږي",
    ready: "چمتو دی", out_for_delivery: "د لېږد په حال کې دی",
    delivered: "وسپارل شو", cancelled: "لغوه شو", refunded: "بېرته ورکړل شو",
  },
  fa: {
    placed: "ثبت شد", accepted: "پذیرفته شد", preparing: "در حال آماده‌سازی",
    ready: "آماده است", out_for_delivery: "در مسیر ارسال",
    delivered: "تحویل شد", cancelled: "لغو شد", refunded: "بازپرداخت شد",
  },
  ur: {
    placed: "درج ہو گیا", accepted: "قبول ہو گیا", preparing: "تیار ہو رہا ہے",
    ready: "تیار ہے", out_for_delivery: "ڈیلیوری کے لیے روانہ ہے",
    delivered: "پہنچا دیا گیا", cancelled: "منسوخ ہو گیا", refunded: "واپس کر دیا گیا",
  },
  en: {
    placed: "placed", accepted: "accepted", preparing: "being prepared",
    ready: "ready", out_for_delivery: "out for delivery",
    delivered: "delivered", cancelled: "cancelled", refunded: "refunded",
  },
};

const templateLanguages: Record<string, string> = {
  ps: "ps_AF",
  fa: "fa",
  ur: "ur",
  en: "en_US",
};

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers });
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = getServiceKey();
  if (!supabaseUrl || !serviceKey) return json({ error: "Server configuration unavailable" }, 500);

  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: hookSecret, error: hookError } = await admin.rpc("internal_get_whatsapp_hook_secret");
  const supplied = request.headers.get("x-qamvio-whatsapp-hook-secret") ?? "";
  if (hookError || typeof hookSecret !== "string" ||
      !constantTimeEquals(supplied, hookSecret)) {
    return json({ error: "Unauthorized" }, 401);
  }

  let payload: { outbox_id?: unknown };
  try {
    payload = await request.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }
  if (typeof payload.outbox_id !== "string") return json({ error: "outbox_id is required" }, 400);

  const accessToken = Deno.env.get("WHATSAPP_ACCESS_TOKEN") ?? "";
  const phoneNumberId = Deno.env.get("WHATSAPP_PHONE_NUMBER_ID") ?? "";
  const templateName = Deno.env.get("WHATSAPP_TEMPLATE_NAME") ?? "qamvio_order_update";
  const graphVersion = Deno.env.get("WHATSAPP_GRAPH_API_VERSION") ?? "v27.0";
  const allowPaid = Deno.env.get("WHATSAPP_ALLOW_PAID_TEMPLATES") === "true";

  if (!accessToken || !phoneNumberId) {
    return json({ error: "WhatsApp Cloud API credentials are not configured; event remains pending" }, 503);
  }

  const { data: claimed, error: claimError } = await admin
    .from("whatsapp_message_outbox")
    .update({ delivery_state: "sending", attempts: 1 })
    .eq("id", payload.outbox_id)
    .eq("delivery_state", "pending")
    .select("id,order_id,recipient_user_id,event_type,status_value,delivery_state,attempts")
    .maybeSingle();

  if (claimError) return json({ error: "Could not claim WhatsApp event" }, 500);
  if (!claimed) return json({ ok: true, ignored: true, reason: "Already processed or not pending" });

  const event = claimed as OutboxRow;
  const fail = async (state: "failed" | "blocked" | "skipped", message: string, status = 200) => {
    await admin.from("whatsapp_message_outbox").update({
      delivery_state: state,
      last_error: message.slice(0, 500),
    }).eq("id", event.id);
    return json({ ok: state === "skipped", state, reason: message }, status);
  };

  if (!allowPaid) {
    return await fail("blocked", "Paid WhatsApp template messages are disabled. No message was sent.");
  }

  const [preference, user, order] = await Promise.all([
    admin.from("whatsapp_notification_preferences").select("enabled")
      .eq("user_id", event.recipient_user_id).maybeSingle(),
    admin.from("users").select("full_name,phone,language,is_active")
      .eq("id", event.recipient_user_id).maybeSingle(),
    admin.from("orders").select("order_no,total,shop_id,buyer_id")
      .eq("id", event.order_id).maybeSingle(),
  ]);

  if (preference.error || user.error || order.error) {
    return await fail("failed", "Could not load order notification details", 500);
  }
  if (preference.data?.enabled !== true || user.data?.is_active !== true) {
    return await fail("skipped", "Buyer has not opted in or account is inactive");
  }
  if (!user.data?.phone || !/^\+[1-9][0-9]{1,14}$/.test(user.data.phone)) {
    return await fail("skipped", "Buyer phone number is missing or invalid");
  }
  if (!order.data || order.data.buyer_id !== event.recipient_user_id) {
    return await fail("failed", "Order does not match the notification recipient", 500);
  }

  const shop = await admin.from("shops").select("name").eq("id", order.data.shop_id).maybeSingle();
  if (shop.error || !shop.data) return await fail("failed", "Could not load shop details", 500);

  const lang = ["ps", "fa", "ur", "en"].includes(user.data.language) ? user.data.language : "en";
  const languageCode = templateLanguages[lang];
  const statusText = statusLabels[lang][event.status_value] ?? event.status_value;
  const amount = String(order.data.total);

  const apiResponse = await fetch(
    `https://graph.facebook.com/${graphVersion}/${encodeURIComponent(phoneNumberId)}/messages`,
    {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        messaging_product: "whatsapp",
        recipient_type: "individual",
        to: user.data.phone.replace("+", ""),
        type: "template",
        template: {
          name: templateName,
          language: { code: languageCode },
          components: [{
            type: "body",
            parameters: [
              { type: "text", text: user.data.full_name || "Customer" },
              { type: "text", text: order.data.order_no },
              { type: "text", text: shop.data.name },
              { type: "text", text: statusText },
              { type: "text", text: amount },
            ],
          }],
        },
      }),
    },
  );

  const responseText = await apiResponse.text();
  let responseData: Record<string, unknown> = {};
  try { responseData = JSON.parse(responseText); } catch { /* keep provider response out of logs */ }

  if (!apiResponse.ok) {
    await admin.from("whatsapp_message_outbox").update({
      delivery_state: "failed",
      last_error: `WhatsApp API returned HTTP ${apiResponse.status}`,
    }).eq("id", event.id);
    console.error("WhatsApp API send failed", apiResponse.status);
    return json({ error: "WhatsApp provider rejected the message", status: apiResponse.status }, 502);
  }

  const messages = Array.isArray(responseData.messages) ? responseData.messages : [];
  const providerId = typeof messages[0]?.id === "string" ? messages[0].id : null;
  await admin.from("whatsapp_message_outbox").update({
    delivery_state: "sent",
    provider_message_id: providerId,
    last_error: null,
    sent_at: new Date().toISOString(),
  }).eq("id", event.id);

  return json({ ok: true, sent: 1, provider_message_id: providerId });
});
