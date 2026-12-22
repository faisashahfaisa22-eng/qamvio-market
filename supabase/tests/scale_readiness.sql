-- Disposable Supabase CI database only. Verify planner-safe RLS and FK indexes.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(2);

DO $test$
DECLARE
  expected text[] := ARRAY[
    'seller_push_tokens_shop_id_idx',
    'chat_messages_author_idx',
    'delivery_otp_state_buyer_id_idx',
    'delivery_otp_state_rider_id_idx',
    'rider_live_location_rider_id_idx',
    'rider_requests_reviewed_by_idx',
    'rider_requests_zone_id_idx'
  ];
  item text;
BEGIN
  FOREACH item IN ARRAY expected LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE indexname = item) THEN
      RAISE EXCEPTION 'Missing scale index: %', item;
    END IF;
  END LOOP;
END
$test$;
SELECT extensions.pass('All scale-readiness foreign-key indexes exist');

DO $test$
DECLARE
  item record;
BEGIN
  FOR item IN
    SELECT policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname='public' AND tablename='seller_push_tokens'
  LOOP
    IF item.policyname IN ('seller_push_tokens_select_own','seller_push_tokens_delete_own')
       AND coalesce(item.qual,'') !~* 'select auth\.uid\(\)' THEN
      RAISE EXCEPTION 'Policy % does not cache auth.uid()', item.policyname;
    END IF;
    IF item.policyname IN ('seller_push_tokens_insert_own','seller_push_tokens_update_own')
       AND coalesce(item.with_check,'') !~* 'select auth\.uid\(\)' THEN
      RAISE EXCEPTION 'Policy % WITH CHECK does not cache auth.uid()', item.policyname;
    END IF;
    IF item.policyname = 'seller_push_tokens_update_own'
       AND coalesce(item.qual,'') !~* 'select auth\.uid\(\)' THEN
      RAISE EXCEPTION 'Policy % USING does not cache auth.uid()', item.policyname;
    END IF;
  END LOOP;
  IF (SELECT count(*) FROM pg_policies WHERE schemaname='public'
      AND tablename='seller_push_tokens'
      AND policyname IN ('seller_push_tokens_select_own','seller_push_tokens_insert_own',
                         'seller_push_tokens_update_own','seller_push_tokens_delete_own')) <> 4 THEN
    RAISE EXCEPTION 'Expected all four seller push-token policies';
  END IF;
END
$test$;
SELECT extensions.pass('Seller push-token RLS policies preserve ownership and use statement-level auth lookup');

SELECT * FROM extensions.finish();
ROLLBACK;
