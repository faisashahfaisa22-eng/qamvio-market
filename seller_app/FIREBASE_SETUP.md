# QAMVIO SELLER Firebase Cloud Messaging

The Seller Android app is registered in Firebase project `qamvio` with package
`com.qamvio.qamvio_seller`.

## Client configuration

`firebase/google-services.json` is the Firebase Android client configuration.
The Android build workflow copies it to `android/app/google-services.json`,
applies the Google Services Gradle plugin, and includes Firebase Messaging.

This file contains a Firebase client API key, not a Firebase Admin private key.
Never add a Firebase service-account private key to this directory or to the app.

## Server credential still required

To send FCM HTTP v1 messages, the backend needs a Firebase service-account JSON
with the Firebase Cloud Messaging API permission for project `qamvio`.

After generating it in Firebase Console → Project settings → Service accounts,
store the complete JSON in Supabase Vault under this exact secret name:

`qamvio_firebase_service_account_json`

Do not commit that file to GitHub, do not put it in the mobile app, and do not
paste it into source code. The Edge Function reads it through a restricted
server-side RPC.

## Runtime flow

1. An approved seller signs in and grants Android notification permission.
2. The app registers its FCM token through an authenticated Supabase RPC.
3. A new order creates the existing `New order received` notification row.
4. A Postgres trigger asynchronously calls `send-seller-push`.
5. The Edge Function authenticates the webhook, obtains a Google OAuth token,
   and sends the FCM HTTP v1 notification to the seller's registered devices.
6. Tokens are removed when a seller signs out or when Firebase reports them
   as unregistered.

Foreground messages are shown in the app. Background/terminated app messages
are displayed by Android from the FCM notification payload, provided the user
has allowed notifications and Android has not force-stopped the app.
