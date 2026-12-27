BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(8);

SELECT extensions.ok(
  to_regclass('public.whatsapp_notification_preferences') IS NOT NULL,
  'WhatsApp preferences table exists');

SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid='public.whatsapp_notification_preferences'::regclass),
  'WhatsApp preferences table has RLS enabled');

SELECT extensions.ok(
  (SELECT column_default LIKE '%false%' FROM information_schema.columns
   WHERE table_schema='public' AND table_name='whatsapp_notification_preferences'
     AND column_name='enabled'),
  'WhatsApp preference defaults to disabled');

SELECT extensions.ok(
  (SELECT count(*) = 3 FROM pg_policies
   WHERE schemaname='public' AND tablename='whatsapp_notification_preferences'
     AND policyname IN (
       'whatsapp_notification_preferences_select_own',
       'whatsapp_notification_preferences_insert_own',
       'whatsapp_notification_preferences_update_own'
     )),
  'buyers have separate own-row select, insert and update policies');

SELECT extensions.ok(
  to_regclass('public.whatsapp_message_outbox') IS NOT NULL,
  'WhatsApp outbox table exists');

SELECT extensions.ok(
  NOT has_table_privilege('anon','public.whatsapp_message_outbox','SELECT')
  AND NOT has_table_privilege('authenticated','public.whatsapp_message_outbox','SELECT'),
  'mobile clients cannot read WhatsApp outbox');

SELECT extensions.ok(
  has_table_privilege('service_role','public.whatsapp_message_outbox','SELECT')
  AND has_table_privilege('service_role','public.whatsapp_message_outbox','INSERT')
  AND has_table_privilege('service_role','public.whatsapp_message_outbox','UPDATE'),
  'server role can process WhatsApp outbox');

SELECT extensions.ok(
  EXISTS (SELECT 1 FROM information_schema.triggers
          WHERE trigger_schema='public' AND event_object_table='orders'
            AND trigger_name='trg_whatsapp_order_insert')
  AND EXISTS (SELECT 1 FROM information_schema.triggers
          WHERE trigger_schema='public' AND event_object_table='orders'
            AND trigger_name='trg_whatsapp_order_status_update'),
  'order insert and status update triggers are installed');

SELECT * FROM extensions.finish();
ROLLBACK;
