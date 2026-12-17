# QAMVIO Google Play Release Readiness

Last reviewed: 2026-12-16

This checklist covers the two Android apps in this repository. A successful CI build is not the same as Play Store approval or a completed production launch.

## App identifiers and build version

| App | Store title | Android application ID | Current version |
|---|---|---|---|
| Buyer | QAMVIO MARKET | `com.qamvio.qamvio_market` | `1.0.2+4` |
| Seller | QAMVIO SELLER | `com.qamvio.qamvio_seller` | `1.0.3+5` |

The number after `+` is the Android version code (currently 4 for both apps). Before uploading, confirm that version code 4 has not already been used in the corresponding Play Console app. Every later upload must use a higher version code.

Both Android CI workflows pin `compileSdk` and `targetSdk` to API 36. Google Play requires new mobile apps and app updates submitted from 31 August 2026 to target Android 16 / API 36 or higher.

## Public privacy and deletion resources

- Privacy policy: https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=privacy
- Account deletion request: https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=delete
- Support contact: info@qamvio.com
- Both apps have an in-app deletion-request control. The public page also accepts deletion requests. Requests are queued for ownership verification and support review; a queued request is not itself completed account deletion.

## Release gates — must be completed before production submission

- [ ] **Account deletion (blocking):** the Buyer and Seller profile screens now expose an in-app deletion-request control, and a public HTTPS deletion-request page is implemented. Before submission, verify both flows end-to-end and operationalise the final deletion/anonymisation procedure. The current Edge Function records requests for support review; it does not automatically delete Auth accounts or personal data. Do not mark this gate complete until verified requests can actually be fulfilled, with legally required records minimised and explained in the privacy policy. See [ACCOUNT_DELETION_RUNBOOK.md](ACCOUNT_DELETION_RUNBOOK.md).
- [ ] **Privacy policy (blocking):** the policy page is implemented at the public HTTPS URL above. Verify that it loads without signing in, review it for accuracy, and add the same URL to both Play Console listings with the contact email.
- [ ] **Data Safety form:** complete it separately for Buyer and Seller using the final app behavior and all SDK/provider data practices. Review the data categories below; they are a starting point, not a substitute for the Play Console declarations.
- [ ] **Store graphics:** supply a QAMVIO-branded 512 × 512 app icon, a 1024 × 500 feature graphic, and clear phone screenshots for each app. The repository currently has no dedicated store-graphics directory.
- [ ] **Play Console app setup:** complete app access instructions, app category, contact details, content rating, target audience, ads declaration, country availability, and required policy declarations.
- [x] **Push backend setup:** Firebase service-account JSON is stored in Supabase Vault as `qamvio_firebase_service_account_json`; a controlled trigger-to-FCM smoke test was accepted by FCM (one device, zero failures). **Manual device acceptance remains:** verify the notification is displayed in foreground, background, and terminated states, and confirm token cleanup on sign-out.
- [ ] **Physical-device acceptance:** install each signed APK on real Android devices and complete the Buyer and Seller test journeys below before promoting the AAB to production.
- [ ] **Play App Signing:** enroll each app in Play App Signing and upload the matching signed AAB. Keep upload keystore backups and passwords in a secure password manager; never commit them to Git.

## Data practices identified in the current repository/backend

Review and confirm these against the final production build before submitting the Data Safety form:

- Both apps create email/password accounts and use email verification and password recovery.
- Buyer flows use account/profile details, phone number, delivery addresses, cart/checkout, orders, and in-app notifications.
- Seller flows use account details, shop information, product/catalog data, inventory, product photos, order fulfilment, wallet history, and payout requests. The Seller app also registers an Android Firebase Cloud Messaging device token to deliver order alerts; review this device identifier in the Data Safety declaration.
- Seller order screens show the buyer's name and delivery address; the Seller app README states that the buyer's phone number is not exposed to sellers.
- The Seller app lets the seller choose product photos and uploads them to Supabase Storage.
- The Supabase project has public `product-media` and `shop-assets` buckets, and a private `delivery-proofs` bucket. Confirm the actual files and access patterns before describing them to users.
- Authentication sessions are stored using the app's secure-storage integration.
- Buyer order details show the recorded order-status timeline, Cash on Delivery method, payment collection state, and delivery milestone.
- Seller order push notifications display in Pashto. Foreground FCM messages also create a high-priority Android notification so they are visible while the Seller app is open. This is status-based tracking; live GPS location is not currently implemented.
- Buyer checkout currently uses Cash on Delivery.
- The current Flutter dependency manifests do not list an advertising or analytics SDK. Re-check transitive dependencies and any later integrations before declaring that the apps contain no ads or analytics.

Backend provider: Supabase. The public app clients must use only the publishable key; never embed a service-role key, database password, or private signing material in either mobile app.

## Manual test checklist

### Buyer app
- [ ] Register a new account; verify the email deep link opens the Buyer app.
- [ ] Sign in, sign out, reset password, and verify recovery deep link.
- [ ] Browse active categories, approved shops, and listed products.
- [ ] Add products from one shop to cart and verify quantities, stock, subtotal, weight, and selected-zone delivery fee.
- [ ] Add/edit a delivery address and complete a Cash on Delivery test order.
- [ ] Confirm order history and notifications show only the signed-in buyer's data.
- [ ] Test poor connectivity, expired sessions, and validation/error states.

### Seller app
- [ ] Register a new seller account and verify the email deep link.
- [ ] Request seller access and verify pending/approved shop states.
- [ ] Create/edit/list a product, upload an image, and adjust stock.
- [ ] Verify seller can access only their own shop/products/orders/wallet.
- [ ] Process allowed order status transitions.
- [ ] Verify wallet history and payout request flow.
- [ ] Confirm buyer phone numbers are not disclosed to sellers.

### Backend and operations
- [ ] Confirm RLS and Storage policies using separate Buyer, Seller, and Admin test accounts.
- [ ] Confirm the `qamvio_private` schema is not exposed through the Data API.
- [ ] Verify Supabase email redirect URLs for both apps.
- [ ] Enable leaked-password protection if the Supabase plan supports it; Supabase documents this feature as Pro plan and above.
- [ ] Confirm production SMTP/email deliverability, support contact, backups, and incident-response ownership.
- [ ] Test Buyer and Seller in-app deletion requests and the public web form; confirm duplicate requests are handled safely and the queue remains inaccessible to anon/authenticated clients.

## Current known outstanding items

1. Account-deletion request controls and the public request page are implemented; support must verify requests and complete deletion/anonymisation under the operations runbook.
2. Public privacy-policy and account-deletion URLs are configured above; verify both URLs are live after Edge Function deployment.
3. Store graphics and final screenshots have not been added to the repository.
4. The Supabase Security Advisor reports leaked-password protection disabled. The setting is available on Pro plan and above; on a Free plan, strengthen the minimum password length and character requirements as a fallback.
5. The owner must confirm that version code 4 is unused in both Play Console apps.
6. Online payment providers are not configured; checkout is Cash on Delivery only. Live GPS rider tracking is not implemented; Buyer tracking is based on order status history and delivery milestones.

## Official policy references

- Google Play target API policy: https://support.google.com/googleplay/android-developer/answer/11926878
- Google Play account deletion requirements: https://support.google.com/googleplay/android-developer/answer/13327111
- Google Play User Data policy: https://support.google.com/googleplay/android-developer/answer/10144311
- Supabase password security: https://supabase.com/docs/guides/auth/password-security
