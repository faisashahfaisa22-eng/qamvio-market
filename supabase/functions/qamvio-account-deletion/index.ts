import { createClient } from "npm:@supabase/supabase-js@2.57.0";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const legacyAnonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const legacyServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

function defaultKey(secretName: string): string {
  const raw = Deno.env.get(secretName);
  if (!raw) return "";
  try {
    const parsed = JSON.parse(raw) as Record<string, string>;
    return parsed.default ?? "";
  } catch {
    return "";
  }
}

const PUBLISHABLE_KEY = legacyAnonKey || defaultKey("SUPABASE_PUBLISHABLE_KEYS");
const SERVICE_KEY = legacyServiceKey || defaultKey("SUPABASE_SECRET_KEYS");

if (!SUPABASE_URL || !PUBLISHABLE_KEY || !SERVICE_KEY) {
  throw new Error("Supabase function environment is missing required API keys.");
}

const admin = createClient(SUPABASE_URL, SERVICE_KEY, {
  auth: { autoRefreshToken: false, persistSession: false },
});

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const securityHeaders = {
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
  "Content-Security-Policy":
    "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'",
};

function htmlResponse(body: string, status = 200): Response {
  return new Response(body, {
    status,
    headers: {
      ...corsHeaders,
      ...securityHeaders,
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      ...securityHeaders,
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function page(title: string, body: string): string {
  return [
    "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">",
    "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">",
    "<meta name=\"theme-color\" content=\"#145c43\">",
    "<title>", title, " · QAMVIO</title>",
    "<style>",
    ":root{color-scheme:light;font-family:system-ui,-apple-system,Segoe UI,sans-serif;color:#17231d;background:#f4f7f5}",
    "*{box-sizing:border-box}body{margin:0}header{background:#145c43;color:#fff;padding:26px 18px}",
    "header .wrap,main,footer{max-width:850px;margin:0 auto}header h1{margin:0;font-size:25px}",
    "header p{margin:7px 0 0;color:#e3f2e9}main{padding:24px 18px 42px}",
    "section,.panel{background:#fff;border:1px solid #dce7e0;border-radius:14px;padding:20px;margin:0 0 16px}",
    "h2{font-size:19px;margin:0 0 10px}h3{font-size:16px;margin:18px 0 7px}",
    "p,li{line-height:1.65}a{color:#145c43}nav{display:flex;gap:16px;flex-wrap:wrap;margin-top:15px}",
    "nav a{color:#fff;font-weight:650}label{display:block;font-weight:650;margin:14px 0 6px}",
    "input,select{width:100%;padding:12px;border:1px solid #b9c9bf;border-radius:9px;font:inherit;background:#fff}",
    "button{margin-top:18px;background:#145c43;color:#fff;border:0;border-radius:9px;padding:12px 18px;font:inherit;font-weight:700;cursor:pointer}",
    "button:disabled{opacity:.6;cursor:wait}.muted{color:#53645a;font-size:14px}.notice{padding:13px;border-radius:9px;background:#edf6ef;margin-top:14px}",
    ".error{background:#fff0ef;color:#8b241c}.hidden{position:absolute;left:-10000px;width:1px;height:1px;overflow:hidden}",
    "footer{padding:0 18px 26px;color:#53645a;font-size:13px}",
    "</style></head><body><header><div class=\"wrap\"><h1>QAMVIO</h1>",
    "<p>QAMVIO MARKET · QAMVIO SELLER</p>",
    "<nav><a href=\"?page=home\">Home</a><a href=\"?page=privacy\">Privacy Policy</a><a href=\"?page=delete\">Delete Account</a></nav>",
    "</div></header><main>", body,
    "</main><footer>Questions? <a href=\"mailto:info@qamvio.com\">info@qamvio.com</a> · Last updated: 16 December 2026</footer></body></html>",
  ].join("");
}

const homePage = page("Account and privacy", [
  "<section><h2>Account and privacy centre</h2>",
  "<p>Use this page to read the QAMVIO privacy policy or submit an account-deletion request for QAMVIO MARKET or QAMVIO SELLER.</p>",
  "<p>د QAMVIO د محرمیت تګلاره ولولئ یا د خپل حساب د حذف غوښتنه ثبت کړئ.</p>",
  "<p><a href=\"?page=privacy\">Read the Privacy Policy</a></p>",
  "<p><a href=\"?page=delete\">Submit an account-deletion request</a></p></section>",
].join(""));

const privacyPage = page("Privacy Policy", [
  "<section><h2>QAMVIO Privacy Policy</h2>",
  "<p><strong>Effective date:</strong> 16 December 2026</p>",
  "<p>This policy applies to QAMVIO MARKET (the buyer app), QAMVIO SELLER (the merchant app), and related support services operated under the QAMVIO name.</p>",
  "<h3>1. Information we collect</h3>",
  "<ul><li><strong>Account and contact details:</strong> name, email address, phone number, language preference and account identifiers.</li>",
  "<li><strong>Buyer information:</strong> saved delivery addresses, delivery instructions, cart and order details, order history and in-app notifications.</li>",
  "<li><strong>Seller information:</strong> shop name and location, shop profile, product listings, inventory, product and shop images, order-fulfilment information, wallet activity and payout requests.</li>",
  "<li><strong>Support information:</strong> messages and details you choose to provide when contacting QAMVIO.</li></ul>",
  "<h3>2. How we use information</h3>",
  "<p>We use this information to create and secure accounts, operate the marketplace, show products and shops, process Cash on Delivery orders, arrange delivery, manage seller operations and payouts, send service notifications, prevent fraud, resolve disputes and respond to support requests.</p>",
  "<h3>3. How information is shared</h3>",
  "<p>We use Supabase for authentication, database, application backend and file storage services. We share only the information needed to fulfil an order with the relevant shop and delivery personnel. We may disclose records when required by law or to protect users and the service. We do not sell personal information.</p>",
  "<h3>4. Payments</h3>",
  "<p>The current buyer checkout uses Cash on Delivery. QAMVIO does not currently collect payment-card details through this checkout flow.</p>",
  "<h3>5. Storage and security</h3>",
  "<p>We use access controls and database security policies to protect account and marketplace information. No internet service can guarantee absolute security; please keep your sign-in credentials private and contact us if you suspect unauthorised access.</p>",
  "<h3>6. Retention</h3>",
  "<p>We keep account information while an account is active and for as long as needed to provide the service. After a verified deletion request, we aim to remove or anonymise personal account information within 30 days once open orders and seller payouts are resolved. We may retain limited order, accounting, payout, fraud-prevention, dispute and audit records where required by law or legitimate business obligations. Backups may retain data until their normal rotation cycle.</p>",
  "<h3>7. Your choices and deletion</h3>",
  "<p>You can request access, correction or deletion of your account through the in-app account settings or the <a href=\"?page=delete\">account-deletion page</a>. We verify account ownership before processing. Seller accounts with open orders, unsettled payouts or legal obligations may need additional review. Where records must be retained, we restrict their use and explain the reason.</p>",
  "<h3>8. Children</h3>",
  "<p>QAMVIO is a general marketplace service and is not designed to collect personal information from children. If you believe a child has provided personal information, contact us so we can review the request.</p>",
  "<h3>9. Changes to this policy</h3>",
  "<p>We may update this policy as the apps or services change. The current version and its effective date will be available on this page.</p>",
  "<h3>10. Contact</h3>",
  "<p>For privacy questions or data requests, email <a href=\"mailto:info@qamvio.com\">info@qamvio.com</a>.</p></section>",
  "<section><h2>د محرمیت لنډ معلومات</h2>",
  "<p>QAMVIO ستاسو د حساب نوم، ایمیل، د اړیکې شمېره، د سپارلو پته، فرمایشونه او د دوکان معلومات د خدمت د وړاندې کولو لپاره کاروي. د فرمایش د بشپړولو لپاره اړین معلومات له اړوند دوکان او د تحویلۍ له کارکوونکو سره شریکېږي.</p>",
  "<p>تاسو د اپ له حساب برخې یا د حساب د حذف له پاڼې څخه د حذف غوښتنه ثبتولی شئ. د هویت له تایید او د خلاصو فرمایشونو او مالي موضوعاتو له حل وروسته، د حذف غوښتنه عموماً په ۳۰ ورځو کې بشپړوو. هغه مالي یا قانوني اسناد چې ساتل یې اړین وي، محدود ساتل کېږي.</p>",
  "<p>د پوښتنو لپاره: <a href=\"mailto:info@qamvio.com\">info@qamvio.com</a></p></section>",
].join(""));

const deletePage = page("Delete your account", [
  "<section><h2>Request account deletion</h2>",
  "<p>You can request deletion of your QAMVIO MARKET or QAMVIO SELLER account here. You can also submit the request from the account/profile screen inside the app.</p>",
  "<p>We verify account ownership before processing. A web request is not proof that you own the account: after submitting, email <a href=\"mailto:info@qamvio.com\">info@qamvio.com</a> from the email address registered to the account and include the request reference shown below.</p>",
  "<form id=\"request-form\">",
  "<label for=\"app_name\">App</label><select id=\"app_name\" name=\"app_name\" required><option value=\"buyer\">QAMVIO MARKET</option><option value=\"seller\">QAMVIO SELLER</option></select>",
  "<label for=\"email\">Email address registered to your account</label><input id=\"email\" name=\"email\" type=\"email\" autocomplete=\"email\" maxlength=\"254\" required>",
  "<div class=\"hidden\" aria-hidden=\"true\"><label for=\"website\">Leave this field empty</label><input id=\"website\" name=\"website\" tabindex=\"-1\" autocomplete=\"off\"></div>",
  "<button id=\"submit\" type=\"submit\">Submit deletion request</button></form>",
  "<div id=\"result\" class=\"notice\" role=\"status\" aria-live=\"polite\" hidden></div>",
  "<p class=\"muted\">For security, we do not delete an account solely because someone enters its email address. Requests are verified with the account owner before processing.</p></section>",
  "<section><h2>What happens after a request?</h2>",
  "<ol><li>We record your request and verify that you control the account email.</li>",
  "<li>We review open orders, seller obligations, payouts and other records that may need to be completed or retained.</li>",
  "<li>After verification and resolution of open obligations, we aim to remove or anonymise personal account information within 30 days.</li></ol>",
  "<h3>Information removed or anonymised</h3>",
  "<p>Where it is not needed for a legal or operational record, this includes sign-in credentials and identities, contact details, saved addresses, notification data and personal seller-account information. User-owned media is reviewed for removal where it is not part of a required business record.</p>",
  "<h3>Information that may be retained</h3>",
  "<p>Order, accounting, payout, fraud-prevention, dispute and audit records may be retained where legally required or necessary to resolve obligations. We minimise or anonymise personal identifiers in retained records where possible. Backups may persist until the normal backup rotation.</p>",
  "<p>Seller accounts with open orders, shop activity or unsettled payouts may require additional review before deletion is completed.</p></section>",
  "<script>",
  "(function(){",
  "var form=document.getElementById(\"request-form\");",
  "var button=document.getElementById(\"submit\");",
  "var result=document.getElementById(\"result\");",
  "form.addEventListener(\"submit\",async function(event){",
  "event.preventDefault();button.disabled=true;result.hidden=false;result.className=\"notice\";result.textContent=\"Submitting your request…\";",
  "var payload={action:\"web-request\",app_name:document.getElementById(\"app_name\").value,email:document.getElementById(\"email\").value.trim(),website:document.getElementById(\"website\").value};",
  "try{var response=await fetch(window.location.pathname,{method:\"POST\",headers:{\"Content-Type\":\"application/json\",\"apikey\":" + JSON.stringify(PUBLISHABLE_KEY) + "},body:JSON.stringify(payload)});",
  "var data=await response.json();if(!response.ok||!data.ok)throw new Error(data.error||\"Request could not be submitted.\");",
  "var ref=data.request_id?\" Reference: \"+data.request_id+\".\":\"\";",
  "result.textContent=\"Your request has been recorded.\"+ref+\" Please email info@qamvio.com from the registered account email and include this reference so we can verify ownership.\";",
  "form.reset();}catch(error){result.className=\"notice error\";result.textContent=\"We could not submit the request. Please email info@qamvio.com for help.\";}",
  "finally{button.disabled=false;}",
  "});})();",
  "</script>",
].join(""));

function validEmail(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const email = value.trim().toLowerCase();
  const at = email.indexOf("@");
  if (
    email.length > 254 ||
    at < 1 ||
    at === email.length - 1 ||
    email.lastIndexOf("@") !== at ||
    !email.slice(at + 1).includes(".") ||
    email.includes(" ")
  ) return null;
  return email;
}

function validApp(value: unknown): "buyer" | "seller" | null {
  return value === "buyer" || value === "seller" ? value : null;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { status: 200, headers: corsHeaders });
  }

  if (req.method === "GET") {
    const pageName = new URL(req.url).searchParams.get("page") ?? "home";
    if (pageName === "privacy") return htmlResponse(privacyPage);
    if (pageName === "delete") return htmlResponse(deletePage);
    return htmlResponse(homePage);
  }

  if (req.method !== "POST") {
    return jsonResponse({ ok: false, error: "Method not allowed." }, 405);
  }

  let body: Record<string, unknown>;
  try {
    const parsed = await req.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return jsonResponse({ ok: false, error: "Invalid request." }, 400);
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return jsonResponse({ ok: false, error: "Invalid JSON request." }, 400);
  }

  const appName = validApp(body.app_name);
  if (!appName) return jsonResponse({ ok: false, error: "Choose a valid QAMVIO app." }, 400);

  if (typeof body.website === "string" && body.website.trim() !== "") {
    return jsonResponse({ ok: true }, 200);
  }

  let email: string | null = null;
  let userId: string | null = null;
  let status: "pending" | "verification_required" = "verification_required";
  let source: "in_app" | "web" = "web";

  if (body.action === "app-request") {
    const authorization = req.headers.get("Authorization") ?? "";
    const token = authorization.toLowerCase().startsWith("bearer ")
      ? authorization.slice(7).trim()
      : "";
    if (!token) return jsonResponse({ ok: false, error: "Sign in to submit this request." }, 401);

    const userClient = createClient(SUPABASE_URL, PUBLISHABLE_KEY, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data, error } = await userClient.auth.getUser(token);
    if (error || !data.user) return jsonResponse({ ok: false, error: "Your session has expired. Sign in again." }, 401);

    email = validEmail(data.user.email);
    if (!email) return jsonResponse({ ok: false, error: "A valid account email is required. Contact support for help." }, 400);

    userId = data.user.id;
    status = data.user.email_confirmed_at ? "pending" : "verification_required";
    source = "in_app";
  } else if (body.action === "web-request") {
    email = validEmail(body.email);
    if (!email) return jsonResponse({ ok: false, error: "Enter a valid email address." }, 400);
    status = "verification_required";
    source = "web";
  } else {
    return jsonResponse({ ok: false, error: "Unsupported request." }, 400);
  }

  const { data: inserted, error: insertError } = await admin
    .from("account_deletion_requests")
    .insert({
      user_id: userId,
      email,
      app_name: appName,
      source,
      status,
    })
    .select("id,status")
    .single();

  if (insertError) {
    if (insertError.code === "23505") {
      return jsonResponse({ ok: true, request_id: null, status: "already_received" }, 200);
    }
    console.error("Unable to record account deletion request:", insertError.message);
    return jsonResponse({ ok: false, error: "We could not record your request. Please contact support." }, 500);
  }

  return jsonResponse({ ok: true, request_id: inserted.id, status: inserted.status }, 201);
});
