-- QAMVIO WhatsApp Cloud API: explicit buyer opt-in preferences.
-- Defaults to disabled; no messages can be sent until the buyer opts in.

CREATE TABLE IF NOT EXISTS public.whatsapp_notification_preferences (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  enabled boolean NOT NULL DEFAULT false,
  enabled_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.whatsapp_notification_preferences ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.whatsapp_notification_preferences FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE ON TABLE public.whatsapp_notification_preferences TO authenticated;

DROP POLICY IF EXISTS whatsapp_notification_preferences_select_own
  ON public.whatsapp_notification_preferences;
CREATE POLICY whatsapp_notification_preferences_select_own
  ON public.whatsapp_notification_preferences
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS whatsapp_notification_preferences_insert_own
  ON public.whatsapp_notification_preferences;
CREATE POLICY whatsapp_notification_preferences_insert_own
  ON public.whatsapp_notification_preferences
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS whatsapp_notification_preferences_update_own
  ON public.whatsapp_notification_preferences;
CREATE POLICY whatsapp_notification_preferences_update_own
  ON public.whatsapp_notification_preferences
  FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));

CREATE OR REPLACE FUNCTION qamvio_private.set_whatsapp_preference_timestamp()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  IF NEW.enabled AND NOT OLD.enabled THEN
    NEW.enabled_at := now();
  ELSIF NOT NEW.enabled THEN
    NEW.enabled_at := NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_whatsapp_preference_timestamp
  ON public.whatsapp_notification_preferences;
CREATE TRIGGER trg_whatsapp_preference_timestamp
  BEFORE UPDATE ON public.whatsapp_notification_preferences
  FOR EACH ROW EXECUTE FUNCTION qamvio_private.set_whatsapp_preference_timestamp();

REVOKE ALL ON FUNCTION qamvio_private.set_whatsapp_preference_timestamp()
  FROM PUBLIC, anon, authenticated;
