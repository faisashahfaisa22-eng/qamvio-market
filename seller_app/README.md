# QAMVIO SELLER

Standalone Flutter Android app for QAMVIO marketplace sellers.

## Included in the first build
- Email/password registration and login with email verification and password recovery
- Strong password validation and email verification
- Seller-role request through the existing `qm_request_seller_role()` RPC
- Shop application and pending/approved/suspended states
- Seller overview dashboard
- Seller order list with status filters (new, accepted, preparing, ready, in delivery, delivered and cancelled) and permitted status transitions
- Seller sees the buyer's name on each order, never the buyer's phone number
- Product creation, editing, listing visibility, soft deletion, image upload and stock adjustments
- Seller wallet balance, reserved balance, transaction history and payout requests
- Seller notifications with read/unread state
- Seller profile and sign-out

## Shared backend
Uses the existing QAMVIO Supabase project and its existing RLS policies, RPC functions, tables and Storage buckets. A minimal client-privilege migration restores only the table/column grants required by the mobile apps; existing RLS policies remain enabled and authoritative. Product stock and soft-delete fields are not directly writable by the app.

## Supabase redirect URL
Add this exact URL to Authentication → URL Configuration → Redirect URLs:

`com.qamvio.qamvio-seller://seller-login-callback`

## Android package
`com.qamvio.qamvio_seller`

## Build
GitHub Actions → Build QAMVIO SELLER Android APK.
Download the `qamvio-seller-android-apk` artifact after the workflow succeeds.
