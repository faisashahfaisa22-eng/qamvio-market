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

## Android builds

- Buyer workflow: GitHub Actions workflow **Build QAMVIO Android APK**, artifact `qamvio-market-android-apk`.
- Seller workflow: GitHub Actions workflow **Build QAMVIO SELLER Android APK**, artifact `qamvio-seller-android-apk`.

Both workflows run Flutter analysis and tests before building a release APK.
