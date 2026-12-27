# QAMVIO MARKET

Flutter Android marketplace buyer app for Afghanistan.

## Current app features
- Pashto-first RTL Material 3 interface
- Email/password registration and login
- Email confirmation and resend-verification flow
- Password reset and recovery deep link
- Supabase session persistence in Android encrypted storage
- Automatic one-time migration of existing sessions from SharedPreferences
- Auth stream error handling and safe sign-out feedback
- Product and category browsing
- Single-shop cart and Cash on Delivery checkout
- Buyer order history, profile and notifications
- Built-in buyer–seller chat that stays inside QAMVIO

## Supabase
Both QAMVIO apps use the same existing Supabase project. The mobile apps use
only the public publishable key; never put service-role keys, database
passwords, SMS provider secrets or signing keystores in this repository.

### Buyer auth redirect URL
Add this exact URL to Supabase Authentication → URL Configuration → Redirect URLs:

`com.qamvio.qamvio-market://login-callback`

## Build
Open **Actions → Build QAMVIO Android APK**. The workflow runs Flutter analyze,
unit tests and a release APK build for pushes and pull requests affecting the
buyer app. With the four Android signing secrets configured, download `qamvio-market-release-apk`; without them, the workflow labels the artifact `qamvio-market-test-apk`. The Seller workflow publishes `qamvio-seller-release-apk` or `qamvio-seller-test-apk` in the same way.

## Local build
```bash
flutter pub get
flutter create --platforms=android --org com.qamvio --project-name qamvio_market .
flutter analyze lib test
flutter test
flutter build apk --release
```

## Backend
The buyer app connects to the existing marketplace schema and RPC functions.
Database schema and production data are not changed by Flutter builds.

## Security review
See [SECURITY_AUDIT.md](SECURITY_AUDIT.md) for the latest read-only Supabase access-control and migration-history audit, including the remaining Dashboard Auth setting.

## Contact

For QAMVIO project enquiries and support, contact the project owner:

- **Email:** faisalsafi273@gmail.com

These contact details are published with the owner's permission.
