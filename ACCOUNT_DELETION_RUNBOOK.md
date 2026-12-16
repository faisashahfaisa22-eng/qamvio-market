# QAMVIO Account Deletion Operations Runbook

Last reviewed: 16 December 2026

This runbook covers account-deletion requests from QAMVIO MARKET and QAMVIO SELLER.

## Important: what the current implementation does

- Both mobile apps expose **د حساب د حذف غوښتنه** in the account/profile screen.
- The public deletion page accepts a request for either app.
- The `qamvio-account-deletion` Edge Function records requests in `public.account_deletion_requests`.
- A successful submission is a **request**, not an automatic account or data deletion. Support must verify ownership, review open obligations, and complete the approved deletion/anonymisation work.
- The request table has Row Level Security enabled and no `anon` or `authenticated` table grants. The Edge Function uses the server-side service key; never put that key in either app or in this repository.

## 1. Review the request queue

Use the Supabase SQL Editor with an authorised operator account:

```sql
select
  id,
  requested_at,
  app_name,
  source,
  status,
  email,
  user_id,
  support_notes
from public.account_deletion_requests
where status in ('pending', 'verification_required', 'processing')
order by requested_at asc;
```

Request states:

- `pending`: submitted from an authenticated app session whose email was confirmed.
- `verification_required`: submitted from the public web form or an app session whose email was not confirmed.
- `processing`: ownership was verified and an operator is reviewing obligations.
- `completed`: approved deletion/anonymisation work has actually been completed.
- `rejected`: the request could not be verified or cannot be fulfilled; record a brief reason.

## 2. Verify account ownership

- For an in-app request, use the stored `user_id` and confirm the account email in Supabase Auth. The function validates the caller's access token when the request is submitted.
- For a web request, `user_id` is null. The email field alone is **not proof of ownership**. Verify that the requester controls the email registered to the account before associating the request with an Auth user.
- Do not disclose whether an email address has an account to an unverified requester.
- Do not put passwords, access tokens, identity documents, or unnecessary personal information in `support_notes`.

After verification, move the request to processing:

```sql
update public.account_deletion_requests
set status = 'processing',
    support_notes = 'Ownership verified; obligation review started.'
where id = '<REQUEST_UUID>'
  and status in ('pending', 'verification_required');
```

## 3. Review obligations before deletion

### Buyer account

Check the buyer's orders and any related refunds or disputes. The order statuses are `placed`, `accepted`, `preparing`, `ready`, `out_for_delivery`, `delivered`, `cancelled`, and `refunded`. Do not treat a delivered order as financially settled without checking its payment status; the marketplace currently uses Cash on Delivery.

```sql
select id, order_no, status, payment_status, total, placed_at
from public.orders
where buyer_id = '<USER_UUID>'
order by placed_at desc;
```

Review saved addresses, notifications, open support matters, refunds, and any legal/accounting retention requirements. Remove or anonymise personal details only where doing so does not break a live order, dispute, or required record.

### Seller account

Check every shop owned by the user, its products, orders, inventory movements, wallet transactions, payouts, and any open refunds. Do not close or delete a shop while orders, payouts, COD settlement, or other obligations remain unresolved.

```sql
select id, name, status
from public.shops
where owner_id = '<USER_UUID>';

select p.id, p.shop_id, p.status, p.amount, p.requested_at, p.paid_at
from public.payouts p
join public.shops s on s.id = p.shop_id
where s.owner_id = '<USER_UUID>'
order by p.requested_at desc;

select o.id, o.order_no, o.status, o.payment_status, o.total, o.placed_at
from public.orders o
join public.shops s on s.id = o.shop_id
where s.owner_id = '<USER_UUID>'
order by o.placed_at desc;
```

If the shop must continue operating, arrange an approved ownership transfer first. Unlist products and suspend shop operations only when appropriate; do not delete product/shop media that is still needed for business records or existing orders.

### Rider or administrator roles

If the account also has a rider role, review assigned deliveries and outstanding cash settlements. If it has an administrator role, transfer administrative duties and settings ownership first; never remove the only working administrator.

## 4. Review Storage ownership

Supabase Auth user deletion can fail while the user still owns Storage objects. Review objects owned by the account before attempting Auth deletion:

```sql
select bucket_id, name, owner_id, owner
from storage.objects
where owner_id = '<USER_UUID>'
   or owner = '<USER_UUID>'::uuid;
```

Do not bulk-delete all files for a seller. Product and shop images may still support active listings, historical orders, or legal records. Transfer or remove files only after their business purpose and retention requirement have been reviewed, using the supported Storage API.

## 5. Do not hard-delete database rows blindly

The current schema deliberately protects transaction history:

- `public.users.id` has a restrictive reference to `auth.users.id`.
- Orders, shops, addresses, inventory, payouts, refunds, rider records, and audit history reference `public.users` with restrictive foreign keys.
- The request table intentionally has no foreign key on `user_id`, so the request record can survive later account removal.

Therefore, deleting the `public.users` row or clicking **Delete user** in Supabase Auth is not a complete deletion workflow and may fail or damage historical relationships. A final hard-delete process needs an approved retention/tombstone migration and a Storage ownership plan. Until that is implemented and tested, do not claim that a request has been completed merely because access was disabled.

## 6. Close the request

Only mark a request completed after the verified account's approved deletion/anonymisation work has actually been carried out and any legally retained records have been minimised. Record only a short operational note.

```sql
update public.account_deletion_requests
set status = 'completed',
    processed_at = now(),
    support_notes = 'Verified request completed; required records retained under retention policy.'
where id = '<REQUEST_UUID>'
  and status = 'processing';
```

If the request cannot be verified or fulfilled, use `rejected` and explain the reason without exposing another user's information:

```sql
update public.account_deletion_requests
set status = 'rejected',
    processed_at = now(),
    support_notes = 'Unable to verify account ownership.'
where id = '<REQUEST_UUID>'
  and status in ('pending', 'verification_required', 'processing');
```

## 7. User communication

Contact the requester at the verified registered email. Explain the outcome, any category of records retained and the reason for retention, and how to follow up. Public support contact: **info@qamvio.com**.

## Public URLs

- Privacy policy: https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=privacy
- Account deletion request: https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=delete
