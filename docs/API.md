# API Reference — Mishwar

Base URL: `https://<project-ref>.supabase.co/functions/v1/mishwar-api`.

Protected routes require `Authorization: Bearer <Supabase access token>`. The publishable key is sent as `apikey`. Never send a service-role/secret key to a browser.

## Customer and catalog
- `GET /health` — database health check.
- `GET /catalog/cities` — active cities.
- `GET /catalog/stores?city_id=<uuid>&vertical=<restaurant|pharmacy|supermarket>` — approved, open, non-demo stores.
- `GET /catalog/stores/:id` and `GET /catalog/stores/:id/products` — public store details and available non-demo products.
- `GET /me` — authenticated profile.
- `GET /addresses` / `POST /addresses` — own saved addresses; coordinates are validated.
- `GET /orders` / `GET /orders/:id` — orders visible under RLS.
- `POST /orders` — server-priced checkout. Body: `{store_id,address_id,items:[{product_id,quantity}],tip_sdg,idempotency_key}`. The server recalculates product prices, delivery distance fee, and freezes the distance-banded courier/platform split (40/60 through 5 km, 50/50 through 12 km, 60/40 above 12 km). It snapshots verified merchant transfer details and the delivery address, creates an order event and returns a one-time 4-digit handover code.
- `POST /orders/:id/receipt` — multipart upload of a receipt image/PDF to a private bucket. File type/size, amount, SHA-256 and transaction reference are checked server-side.
- `POST /orders/:id/transition` — guarded state transition. Body: `{expected_status,next_status,reason?}`. Actor role and city scope are enforced in Postgres.
- `POST /orders/:id/handover` — courier submits the one-time 4-digit code. Invalid attempts are counted; successful verification is required before delivery.

## Merchant
- `GET /merchant/stores` — stores owned by the authenticated merchant.
- `GET /merchant/orders` — orders for owned stores, including short-lived signed receipt previews.
- `GET /merchant/stores/:id/payment-profile` / `POST /merchant/stores/:id/payment-profile` — manage transfer details. Editing bank details invalidates previous owner verification.
- `POST /merchant/orders/:id/verify-payment` — store owner/authorized finance staff verifies or rejects a specific receipt.

## Courier
- `GET /courier/profile` — courier approval and availability.
- `GET /courier/offers` — active offers with delivery address snapshots.
- `POST /courier/offers/:id/respond` — accept or decline a 60-second offer.
- `POST /courier/availability` — go online/offline after approval.
- `POST /courier/location` — append a GPS point after explicit location permission.
- `GET /courier/earnings` — delivered-order earnings, tips and recorded payouts.
- `POST /courier/emergency` — record an incident, set courier offline and queue it for admin review; it does not contact emergency services.

## Owner/admin
- `GET /admin/overview`, `/admin/couriers`, `/admin/orders/ready`, `/admin/incidents`, `/admin/alerts`, `/admin/payment-profiles` — operational queues.
- `POST /admin/orders/:id/dispatch` — automatically offer the order to the nearest eligible approved online courier for 60 seconds.
- `POST /admin/stores/:id/verify-payment-profile` — owner-only approval of merchant bank details.

## Important behavior
- Checkout is idempotent per customer and key. A replay returns the existing order and rotates the unverified handover code rather than creating a duplicate.
- Customer transfers store-order funds directly to the merchant. The API does not collect or hold those funds.
- At delivery, the ledger posts a balanced journal: debit `STORE_RECEIVABLE` for delivery fee plus tip, credit `PLATFORM_DELIVERY_SHARE` and `COURIER_PAYABLE` using the order's frozen distance-band shares; tips are 100% courier payable. Merchant receivable remains outstanding until settlement.
- Direct order/receipt writes are revoked; privileged state changes pass through private, actor-checked, audited database functions.
- Receipt files are stored in a private bucket. Duplicate SHA-256 or transfer references are flagged; repeated strikes can block the account.
- A merchant's transfer details must be owner-verified before the store can accept checkout.
- Dispatch selects the nearest eligible online courier in the order's city with GPS fresher than three minutes. Each offer expires after 60 seconds; decline/timeout advances to the next eligible courier. After 10 minutes without acceptance, an admin alert is created.

## Not yet implemented or live
Merchant/courier onboarding and document approval UI, staff permissions UI, QR display/scan (current handover is a 4-digit code), live GPS streaming/realtime, merchant settlement execution, driver payout execution, bank reconciliation, refunds/disputes, public tracking, maps/routing, chat, AI Office, WhatsApp, push notifications and production owner MFA/phone verification.
