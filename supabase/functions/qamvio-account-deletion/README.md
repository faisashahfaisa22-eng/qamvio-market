# QAMVIO account deletion function

- GET `?page=privacy`: public privacy policy.
- GET `?page=delete`: public account-deletion request form.
- POST `{ action: "web-request", app_name, email, website }`: creates a verification-required request.
- POST `{ action: "app-request", app_name }` with a valid Supabase access token: creates an authenticated request.

The function never deletes an account automatically. Support reviews requests because the marketplace schema intentionally protects order, shop and financial history with restrictive foreign keys. The function gateway JWT check is disabled to allow public HTML access; it independently validates the bearer token for every in-app request. The service key is read only from Supabase Edge Function environment secrets.
