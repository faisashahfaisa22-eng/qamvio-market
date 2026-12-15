# QAMVIO Mobile Apps

QAMVIO is split into two independently installable Android applications that share one Supabase backend.

## Applications

| App | Source | Android application ID | Display name |
|---|---|---|---|
| Buyer | Repository root | `com.qamvio.qamvio_market` | QAMVIO MARKET |
| Seller | `seller_app/` | `com.qamvio.qamvio_seller` | QAMVIO SELLER |

## Authentication requirements

- Both apps require email/password authentication, include an email-verification resend flow, and let users request a password-reset email.
- Registration enforces a strong password: at least 8 characters, with uppercase and lowercase letters, a number and a symbol.
- Keep email confirmation enabled in Supabase Auth.
- Password recovery uses the same app-specific deep-link redirect configured below. When the user opens the recovery email, the app asks for a new strong password.
- The requested 3,000-second verification-link / email OTP expiry is a Supabase Dashboard setting, not a database setting. Set it under Authentication → Providers → Email → Email OTP Expiration to `3000` seconds. This controls the email confirmation link / OTP validity; it does not make the user's password expire.
- Project-level Auth settings must be checked in the Supabase Dashboard.

## Supabase Auth redirect URLs

Add both URLs in Supabase Dashboard → Authentication → URL Configuration → Redirect URLs:

- Buyer: `com.qamvio.qamvio-market://login-callback`
- Seller: `com.qamvio.qamvio-seller://seller-login-callback`

The two apps use separate deep-link schemes so an email verification link opens the correct app.

## Dashboard security checklist

These are project-level settings and cannot be changed by the mobile apps or database migrations. Verify them in the Supabase Dashboard before public release:

- **API → Exposed schemas:** keep `qamvio_private` out of the exposed schema list. RLS policies use functions in this schema internally; it must not become a client-facing PostgREST API schema.
- **Authentication → URL Configuration:** confirm both app redirect URLs above are saved.
- **Authentication → Providers → Email:** keep email confirmation enabled and make the server-side password strength rules match the apps (minimum 8 characters, uppercase, lowercase, number and symbol).
- **Authentication → Password security:** enable leaked-password protection if the project's plan supports it. The current Security Advisor reports that this setting is disabled. Supabase documents this feature as available on Pro and above: https://supabase.com/docs/guides/auth/password-security.

The database audit confirmed that the client roles cannot create objects in `public`, cannot directly read sensitive tables, and cannot grant themselves the Admin role. Do not remove the `qamvio_private` schema's internal grants without first redesigning the RLS helper functions that depend on them.

## Seller customer privacy

- QAMVIO SELLER order details show the buyer's name only.
- Buyer phone numbers are not selected or displayed in the Seller app.
- The order stores a name snapshot at placement time. A database trigger fills it from the buyer profile, and the Seller app receives only this name field.
- The name field is readable only on orders already visible to an authorized order party under the existing order RLS policy.

## Shared backend

Both apps use the existing QAMVIO Supabase project. The Seller app uses the existing seller-role, shop, product, stock, order, wallet and payout RPCs. RLS policies remain enabled; the mobile-client grants are deliberately limited by role and, for product updates, by column.

## Buyer order tracking

- QAMVIO MARKET lists the buyer's own orders and supports filtering by status: new, accepted, preparing, ready, out for delivery, delivered, cancelled and refunded.
- Buyers can cancel orders while the backend allows cancellation and must provide a reason.
- Buyers can see order items, totals and delivery area details.

## Buyer checkout prerequisite

The Buyer app has checkout, order history, cancellation and order-status notifications. An active Jalalabad City zone is configured in Supabase: Nangarhar / Jalalabad, AFN 50 base delivery (first kg included), AFN 10 for each additional kg, AFN 200 minimum order, and free delivery from AFN 2,000. The order RPC calculates the final fee server-side and validates the zone. Other districts are not enabled yet.

## Android builds and production signing

- Buyer workflow: GitHub Actions workflow **Build QAMVIO Android APK**.
- Seller workflow: GitHub Actions workflow **Build QAMVIO SELLER Android APK**.
- Without signing secrets, the workflows publish clearly named **test APK** artifacts. These are not Play Store release builds.
- With all signing secrets configured, the workflows sign both APKs with the upload keystore, verify the APK signature using Android `apksigner`, and publish **release APK** artifacts.
- Both workflows run Flutter analysis, Flutter tests, and Python tests for the signing helper before building.

### One-time GitHub Actions secrets

Create one Android upload keystore and keep a secure offline backup. The same upload key can sign both QAMVIO apps because they have different Android application IDs.

Generate the key locally (do not commit the keystore):

```bash
keytool -genkeypair -v -keystore qamvio-upload.jks -storetype JKS -keyalg RSA -keysize 4096 -validity 10000 -alias qamvio-upload
```

Convert the keystore to one-line Base64:

- Linux: `base64 -w 0 qamvio-upload.jks`
- macOS: `base64 < qamvio-upload.jks | tr -d '\\n'`
- PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("qamvio-upload.jks"))`

In GitHub → repository **Settings → Secrets and variables → Actions**, add these repository secrets:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64 output from the keystore file |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password chosen during key generation |
| `ANDROID_KEY_ALIAS` | `qamvio-upload` |
| `ANDROID_KEY_PASSWORD` | Password for the key alias |

Never put the keystore, passwords, or Base64 keystore data in source control, issues, or pull-request comments. Do not lose the keystore or its passwords: future updates to the same Play Store app must use the registered upload key (or the official Play App Signing key-reset process).

After all four secrets are saved, run both Android workflows manually from **Actions → Build QAMVIO Android APK / Build QAMVIO SELLER Android APK → Run workflow**. The workflows will then produce signature-verified release APK artifacts.
