# Account deletion operations — QAMVIO

## Public URLs

- Account deletion request: https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=delete
- Privacy policy: https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=privacy
- Support: info@qamvio.com

## Request flow

- In-app requests are authenticated against Supabase Auth and stored as `pending` when the email is verified, or `verification_required` when it is not.
- Public web requests are stored as `verification_required`. The requester is asked to email from the registered account address and include the request reference.
- The public endpoint never deletes an account based only on an email address.
- The function uses a server-only Supabase secret/service key. No privileged key is included in either mobile app or in the public HTML.
- Requests are stored in `public.account_deletion_requests`. The table has RLS enabled and no grants to `anon` or `authenticated`; only the server-side service role can access it.

## Support review

1. Open Supabase Dashboard → Table Editor → `public.account_deletion_requests`.
2. Confirm the request reference and verify the requester controls the registered email. Do not rely only on an email typed into the public form.
3. Check open orders, refunds, payouts, wallet transactions, seller shop ownership, rider duties and any legal/audit hold.
4. Resolve or transfer open obligations before removing account access. Preserve only records required for legal, accounting, dispute or fraud-prevention purposes, and anonymise personal identifiers where possible.
5. Remove or anonymise saved addresses, notification data, profile contact details and user-owned media that is not part of a required business record.
6. Process the Auth account deletion only after dependent references and Storage ownership have been handled. The current schema intentionally uses restrictive foreign keys for marketplace and financial history; do not force-delete an Auth user or cascade-delete order/financial history.
7. Update the request status to `processing`, then `completed` when deletion/anonymisation is complete. Add a concise support note and processed timestamp. If it cannot proceed, use `rejected` and document the reason.

## Useful support query

```sql
select id, email, app_name, source, status, requested_at, processed_at, support_notes
from public.account_deletion_requests
order by requested_at desc;
```

## Status update example

```sql
update public.account_deletion_requests
set status = 'processing', support_notes = 'Ownership verified; reviewing open obligations.'
where id = '<request-uuid>';
```

Do not expose this table through a mobile client or public API. Do not place service-role/secret keys in source control.
