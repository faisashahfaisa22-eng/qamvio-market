-- QAMVIO WhatsApp Cloud API: opt-in, transactional outbox and order-event dispatch.
-- No WhatsApp messages are sent until Meta credentials, approved templates and explicit paid-send approval are configured.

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

DROP POLICY IF EXISTS whatsapp_notification_preferences_select_own ON public.whatsapp_notification_preferences;
CREATE POLICY whatsapp_notification_preferences_select_own
  ON public.whatsapp_notification_preferences FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
DROP POLICY IF EXISTS whatsapp_notification_preferences_insert_own ON public.whatsapp_notification_preferences;
CREATE POLICY whatsapp_notification_preferences_insert_own
  ON public.whatsapp_notification_preferences FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));
DROP POLICY IF EXISTS whatsapp_notification_preferences_update_own ON public.whatsapp_notification_preferences;
CREATE POLICY whatsapp_notification_preferences_update_own
  ON public.whatsapp_notification_preferences FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));

CREATE OR REPLACE FUNCTION qamvio_private.set_whatsapp_preference_timestamp()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  NEW.updated_at := now();
  IF NEW.enabled THEN
    IF TG_OP = 'INSERT' OR NOT OLD.enabled THEN NEW.enabled_at := now(); END IF;
  ELSE
    NEW.enabled_at := NULL;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.set_whatsapp_preference_timestamp() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_whatsapp_preference_timestamp ON public.whatsapp_notification_preferences;
CREATE TRIGGER trg_whatsapp_preference_timestamp
  BEFORE INSERT OR UPDATE ON public.whatsapp_notification_preferences
  FOR EACH ROW EXECUTE FUNCTION qamvio_private.set_whatsapp_preference_timestamp();

CREATE TABLE IF NOT EXISTS public.whatsapp_message_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  recipient_user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  event_type text NOT NULL CHECK (event_type IN ('order_placed','order_status')),
  status_value text NOT NULL,
  delivery_state text NOT NULL DEFAULT 'pending'
    CHECK (delivery_state IN ('pending','sending','sent','failed','blocked','skipped')),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  provider_message_id text,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  UNIQUE (order_id, event_type, status_value)
);
ALTER TABLE public.whatsapp_message_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.whatsapp_message_outbox FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.whatsapp_message_outbox TO service_role;
CREATE INDEX IF NOT EXISTS whatsapp_message_outbox_pending_idx
  ON public.whatsapp_message_outbox (delivery_state, created_at)
  WHERE delivery_state IN ('pending','failed');

-- A random internal webhook secret is stored in Supabase Vault, never in the mobile app.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets WHERE name = 'qamvio_whatsapp_hook_secret'
  ) THEN
    PERFORM vault.create_secret(
      encode(gen_random_bytes(32), 'hex'),
      'qamvio_whatsapp_hook_secret',
      'Internal QAMVIO order-event webhook authentication secret'
    );
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.internal_get_whatsapp_hook_secret()
RETURNS text LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT decrypted_secret
  FROM vault.decrypted_secrets
  WHERE name = 'qamvio_whatsapp_hook_secret'
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.internal_get_whatsapp_hook_secret() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_get_whatsapp_hook_secret() TO service_role;

CREATE OR REPLACE FUNCTION public.dispatch_whatsapp_order_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_event_type text;
  v_status text;
  v_outbox_id uuid;
  v_hook_secret text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_event_type := 'order_placed';
    v_status := NEW.status;
  ELSIF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
    v_event_type := 'order_status';
    v_status := NEW.status;
  ELSE
    RETURN NEW;
  END IF;

  -- Never queue messages unless the buyer has explicitly opted in and has a phone number.
  IF NOT EXISTS (
    SELECT 1
    FROM public.whatsapp_notification_preferences p
    JOIN public.users u ON u.id = p.user_id
    WHERE p.user_id = NEW.buyer_id
      AND p.enabled = true
      AND u.phone IS NOT NULL
      AND u.is_active = true
  ) THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.whatsapp_message_outbox(order_id, recipient_user_id, event_type, status_value)
  VALUES (NEW.id, NEW.buyer_id, v_event_type, v_status)
  ON CONFLICT (order_id, event_type, status_value) DO NOTHING
  RETURNING id INTO v_outbox_id;

  IF v_outbox_id IS NULL THEN RETURN NEW; END IF;

  SELECT decrypted_secret INTO v_hook_secret
  FROM vault.decrypted_secrets
  WHERE name = 'qamvio_whatsapp_hook_secret'
  LIMIT 1;

  IF v_hook_secret IS NULL OR length(v_hook_secret) < 32 THEN
    RAISE WARNING 'QAMVIO WhatsApp hook secret is unavailable; outbox event remains pending';
    RETURN NEW;
  END IF;

  -- pg_net runs asynchronously; order placement/status updates never wait on WhatsApp.
  PERFORM net.http_post(
    url := 'https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-whatsapp-send',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-qamvio-whatsapp-hook-secret', v_hook_secret
    ),
    body := jsonb_build_object('outbox_id', v_outbox_id)
  );
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.dispatch_whatsapp_order_event() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_whatsapp_order_insert ON public.orders;
CREATE TRIGGER trg_whatsapp_order_insert
  AFTER INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.dispatch_whatsapp_order_event();

DROP TRIGGER IF EXISTS trg_whatsapp_order_status_update ON public.orders;
CREATE TRIGGER trg_whatsapp_order_status_update
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.dispatch_whatsapp_order_event();
