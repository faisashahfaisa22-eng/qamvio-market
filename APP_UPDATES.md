# QAMVIO app updates

QAMVIO MARKET and QAMVIO SELLER share one update checker in `packages/qamvio_ui`.
Each app reads its own entry from `app_updates.json` when it opens. The check has a
short timeout and fails open: no internet or an unavailable manifest never blocks
sign-in or normal app use.

## What users see

- Optional update: the app shows the current and new versions, release notes, and
  **Update now** / **Later** actions.
- Required update: the app blocks dismissal and offers **Update now**.
- The download opens the official QAMVIO GitHub Release asset. On Android, the user
  must confirm installation in the Android installer. Android does not permit an
  ordinary app to silently install its own APK.
- The app only accepts HTTPS download links for the two named QAMVIO release assets.

## First rollout

The existing installed builds do not contain the update checker. Users must install
the first update-enabled build once through the normal APK installation process.
After that, future versions are detected inside the app.

## Publishing a future update

1. Increase the version and build number in the root `pubspec.yaml` (Buyer) and/or
   `seller_app/pubspec.yaml` (Seller). Keep each Android application ID unchanged.
2. Merge the code and version changes into `main`.
3. Open **GitHub → Actions → Publish QAMVIO App Updates → Run workflow** and run it
   from `main`. Add the release notes.
4. For a mandatory update, set **Force update** or raise the minimum supported
   version for the affected app. For a normal update, leave these settings unchanged.
5. The workflow analyzes and tests both apps, builds and verifies signed APKs (and
   App Bundles), publishes permanent assets to a GitHub Release, then updates
   `app_updates.json`. Apps display the update on their next launch.

The release workflow requires the existing four Android signing secrets:
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
and `ANDROID_KEY_PASSWORD`. Always use the same upload keystore for future APKs;
otherwise Android will reject an update over the installed app. Never commit the
keystore or passwords.

This update path is free to operate with the existing GitHub repository and Actions
quota. It does not require a paid update service or any Supabase schema changes.