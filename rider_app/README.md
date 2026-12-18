# QAMVIO Rider foundation

Flutter source for approved riders using existing Supabase RPCs. Generate Android platform files with flutter create --platforms=android . inside rider_app, then flutter pub get and flutter analyze. Supply SUPABASE_URL and SUPABASE_ANON_KEY via dart-defines. Never use service role keys.

This is not a production Uber dispatch implementation. Existing administrator assignment remains in place. Next: approved self-registration, atomic zone-based claim for paid orders, GPS matching, private document upload, buyer OTP verification, payout ledger, notifications, localization and Android CI. No cash collection or completion action is enabled in this prototype. Existing admin RPC currently sets COD to total even for prepaid orders; correct and test that server behavior before enabling pickup. No live database changes.
