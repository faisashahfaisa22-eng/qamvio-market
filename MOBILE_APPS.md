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

## Shared Flutter package

Both apps use the local `packages/qamvio_core` Dart package for common authentication utilities:
- Shared password-strength validation.
- Shared safe Pashto mapping for Supabase Auth errors.
- App-specific Supabase redirect URLs and encrypted session storage remain in each app until a later refactoring step.

Both Android CI workflows include `packages/**` changes and analyze the shared package source.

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
- When all four signing secrets are available, each workflow signs its APK with the QAMVIO upload keystore, verifies the APK using Android `apksigner`, and publishes a release artifact:
  - Buyer: `qamvio-market-release-apk`
  - Seller: `qamvio-seller-release-apk`
- If all four secrets are absent, the workflows publish clearly labelled test artifacts instead. A partially configured secret set fails the workflow rather than silently producing a test-signed release.
- Both workflows run Flutter analysis, Flutter tests, and the Python signing-helper tests before building.

### GitHub Actions signing secrets

The repository uses these four Actions repository secrets:

| Secret | Purpose |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | One-line Base64 content of `qamvio-upload.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | `qamvio-upload` |
| `ANDROID_KEY_PASSWORD` | Password for the `qamvio-upload` alias |

The workflows create the temporary keystore and `key.properties` file on the GitHub runner, configure the generated Android Gradle project, verify the resulting APK signature, and remove the signing files at the end of the job. The keystore and passwords must never be committed to the repository. Keep a secure offline backup of the original `.jks` file and both passwords; future updates to the same Play Store app must use the registered upload key or the official Play App Signing key-reset process.

Run each workflow from GitHub **Actions → Run workflow** after the four repository secrets are saved. A successful run provides the corresponding release APK artifact for download.
