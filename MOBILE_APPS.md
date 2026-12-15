# QAMVIO Mobile Apps

QAMVIO is split into two independently installable Android applications that share one Supabase backend.

## Applications

| App | Source | Android application ID | Display name |
|---|---|---|---|
| Buyer | Repository root | `com.qamvio.qamvio_market` | QAMVIO MARKET |
| Seller | `seller_app/` | `com.qamvio.qamvio_seller` | QAMVIO SELLER |

## Supabase Auth redirect URLs

Add both URLs in Supabase Dashboard → Authentication → URL Configuration → Redirect URLs:

- Buyer: `com.qamvio.qamvio-market://login-callback`
- Seller: `com.qamvio.qamvio-seller://seller-login-callback`

The two apps use separate deep-link schemes so an email verification link opens the correct app.

## Shared backend

Both apps use the existing QAMVIO Supabase project. The Seller app uses the existing seller-role, shop, product, stock, order, wallet and payout RPCs. RLS policies remain enabled; the mobile-client grants are deliberately limited by role and, for product updates, by column.

## Buyer checkout prerequisite

The Buyer app has checkout, order history, cancellation and order-status notifications. An active Jalalabad City zone is configured in Supabase: Nangarhar / Jalalabad, AFN 50 base delivery (first kg included), AFN 10 for each additional kg, AFN 200 minimum order, and free delivery from AFN 2,000. The order RPC calculates the final fee server-side and validates the zone. Other districts are not enabled yet.

## Android builds

- Buyer workflow: GitHub Actions workflow **Build QAMVIO Android APK**, artifact `qamvio-market-android-apk`.
- Seller workflow: GitHub Actions workflow **Build QAMVIO SELLER Android APK**, artifact `qamvio-seller-android-apk`.

Both workflows run Flutter analysis and tests before building a release APK.
