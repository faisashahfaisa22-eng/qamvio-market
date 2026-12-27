# QAMVIO WhatsApp Cloud API

This integration is deliberately fail-closed. It sends only transactional order updates to buyers who explicitly enable WhatsApp notifications in the Buyer profile.

## Required Meta setup
1. Create/configure a Meta Business Portfolio and a Meta Developer app with WhatsApp product.
2. Add and verify the QAMVIO business phone number in WhatsApp Manager. API-only registration can disconnect the WhatsApp Business App account; back up chats first. Do not delete or migrate the app account until the owner has completed Meta setup and is ready.
3. Obtain the WhatsApp Business Account ID, Phone Number ID and a System User access token with `whatsapp_business_management` and `whatsapp_business_messaging`.
4. Create and obtain approval for the Utility template `qamvio_order_update` in each required language: `ps_AF`, `fa`, `ur`, and `en_US`. The template body must contain exactly five body variables, in this order: buyer name, order number, shop name, order status, total amount.
5. Add Supabase Edge Function secrets:
   - `WHATSAPP_ACCESS_TOKEN`
   - `WHATSAPP_PHONE_NUMBER_ID`
   - `WHATSAPP_TEMPLATE_NAME` (optional; defaults to `qamvio_order_update`)
   - `WHATSAPP_GRAPH_API_VERSION` (optional; defaults to `v27.0`)
   - `WHATSAPP_ALLOW_PAID_TEMPLATES` (must remain `false` until the owner explicitly approves paid template sending)
6. Deploy the `qamvio-whatsapp-send` Edge Function.

## Cost protection
`WHATSAPP_ALLOW_PAID_TEMPLATES` defaults to disabled. When disabled, no WhatsApp message is sent and the event is marked blocked. Do not enable it without the owner's explicit approval after checking Meta's current country/category pricing. This prevents accidental paid sends.

## Buyer consent
The Buyer profile has a WhatsApp notification switch. It defaults to off and records the buyer's explicit choice. RLS limits each buyer to their own preference row.

## Events
An order placement and each distinct order status change create an idempotent outbox row. The database calls the Edge Function asynchronously through pg_net. WhatsApp failures do not roll back orders.

## Important
The migration creates an internal random hook secret in Supabase Vault. Never place Meta access tokens in Flutter source code or GitHub. The current WhatsApp Business App number is not disconnected by this code. API registration and OTP verification are a separate owner-controlled Meta step.
