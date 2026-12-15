# QAMVIO SELLER

Standalone Flutter Android app for QAMVIO marketplace sellers.

## Included in the first build
- Email/password registration and login
- Strong password validation and email verification
- Seller-role request through the existing `qm_request_seller_role()` RPC
- Shop application and pending/approved/suspended states
- Seller overview dashboard
- Seller order list and permitted status transitions
- Product creation, optional product image upload, and stock adjustments
- Seller profile and sign-out

## Shared backend
Uses the existing QAMVIO Supabase project and its existing RLS policies, RPC functions, tables and Storage buckets. It does not create or alter the database schema.

## Supabase redirect URL
Add this exact URL to Authentication → URL Configuration → Redirect URLs:

`com.qamvio.qamvio-seller://seller-login-callback`

## Android package
`com.qamvio.qamvio_seller`

## Build
GitHub Actions → Build QAMVIO SELLER Android APK.
Download the `qamvio-seller-android-apk` artifact after the workflow succeeds.
