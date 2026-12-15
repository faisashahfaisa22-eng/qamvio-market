# QAMVIO SELLER

Standalone Flutter Android app for QAMVIO marketplace sellers.

## Included features
- Email/password registration and login with email verification
- Password recovery through an Android deep link
- Encrypted Supabase session persistence with one-time migration from the
  previous SharedPreferences session
- Auth stream error handling, safe sign-out and friendly Pashto auth errors
- Seller-role request through `qm_request_seller_role()`
- Shop application and pending/approved/suspended states
- Seller overview dashboard
- Seller order list and permitted status transitions
- Buyer name shown on orders; buyer phone number is not exposed
- Product creation, editing, listing visibility, soft deletion, image upload
  and stock adjustments
- Seller wallet, transaction history and payout requests
- Seller notifications, profile and sign-out

## Shared backend
Uses the existing QAMVIO Supabase project, RLS policies, RPC functions, tables
and Storage buckets. Product stock and soft-delete fields are not directly
writable by the app.

## Supabase redirect URL
Add this exact URL to Authentication → URL Configuration → Redirect URLs:

`com.qamvio.qamvio-seller://seller-login-callback`

## Android package
`com.qamvio.qamvio_seller`

## Build
Open **Actions → Build QAMVIO SELLER Android APK**. The workflow runs Flutter
analyze, unit tests and a release APK build for pushes and pull requests
affecting the seller app. Download the `qamvio-seller-android-apk` artifact
after success.
