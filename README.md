# QAMVIO MARKET

Flutter Android marketplace frontend connected to the existing QAMVIO Supabase project.

## Current app features
- Pashto / RTL Material 3 layout
- Phone OTP authentication (requires Supabase Phone Auth + SMS provider)
- Buyer home screen
- Live category and listed product reads
- Local cart (single-shop cart, matching one-shop-per-order backend design)
- Buyer profile and sign-out

## Build on GitHub Actions
Open **Actions → Build QAMVIO Android APK → Run workflow**.
When the run completes, download the `qamvio-market-android-apk` artifact.

## Local build
```bash
flutter pub get
flutter create --platforms=android --org com.qamvio --project-name qamvio_market .
flutter build apk --release
```

## Security
Only the Supabase publishable key is used by the client. Never put service_role keys,
database passwords, SMS provider secrets, or signing keystores in this repository.

## Backend
This app does not alter the Supabase database. It reads the existing public categories,
products, product_images and users tables. Order placement, address selection, seller,
rider and admin workflows are scheduled for the next integration phase.
