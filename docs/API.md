# API Reference — Mishwar

Base URL: `https://<project-ref>.supabase.co/functions/v1/mishwar-api`.

Protected routes require `Authorization: Bearer <Supabase access token>`. The publishable key is sent as `apikey`. Never send a service-role/secret key to a browser.

## Implemented Edge Function routes
- `GET /health` — checks the Postgres-backed cities table.
- `GET /catalog/cities` — active cities.
- `GET /catalog/stores?city_id=<uuid>&vertical=<restaurant|pharmacy|supermarket>` — approved, open, non-demo stores only; public RLS applies.
- `GET /me` — authenticated user's profile.
- `GET /catalog/stores/:id` — public details for one approved/open store.
- `GET /catalog/stores/:id/products` — available, non-demo products for a store.
- `GET /addresses` / `POST /addresses` — authenticated user's saved delivery addresses. Coordinates are validated server-side.
- `GET /orders` — orders visible to the current authenticated user under RLS.
- `POST /orders/:id/receipt` — multipart upload of a receipt image/PDF to a private bucket; amount, SHA-256 and transfer reference are checked server-side.
- `POST /merchant/orders/:id/verify-payment` — store owner/authorized finance staff verifies or rejects a specific receipt.
- `GET /merchant/stores/:id/payment-profile` / `POST /merchant/stores/:id/payment-profile` — manage bank transfer instructions. Any bank-detail edit invalidates previous owner verification.
- `POST /admin/stores/:id/verify-payment-profile` — owner-only approval of merchant payment details.
- `GET /merchant/stores` — stores owned by the authenticated merchant.
- `GET /merchant/orders` — orders for owned stores, with short-lived signed receipt previews.
- `GET /courier/profile` — approved courier profile and availability.
- `GET /courier/offers` — unexpired offers assigned to the current courier, with a delivery-address snapshot.
- `POST /courier/offers/:id/respond` — accept or decline a time-limited dispatch offer.
- `POST /courier/availability` — go online/offline after approval.
- `GET /courier/earnings` — delivered-order earnings, tips and recorded payouts.
- `POST /courier/emergency` — records an incident, pauses new offers by setting the courier offline, and alerts the Mishwar admin queue; it does not call emergency services.
- `GET /admin/overview`, `/admin/couriers`, `/admin/orders/ready`, `/admin/incidents`, `/admin/payment-profiles` — owner/admin operational queues and payment-profile approvals.
- `POST /admin/orders/:id/dispatch` — create a 90-second offer for an approved online courier.
- `POST /courier/location` — append a GPS point for an approved courier.
- `GET /orders/:id` — order details visible to its customer, merchant, assigned courier or owner.
- `POST /orders` — server-priced store checkout. Body: `{store_id,address_id,items:[{product_id,quantity}],tip_sdg,idempotency_key}`. The database recalculates prices and delivery fee, freezes the courier/platform split, creates an order event, and returns a one-time 4-digit handover code. Payment remains pending until the store verifies the bank transfer.
- `POST /orders/:id/transition` — guarded state transition. Body: `{expected_status,next_status,reason?}`. Actor role and city scope are enforced in Postgres.
- `POST /orders/:id/handover` — courier submits the 4-digit code. Invalid attempts are counted; successful verification is required before delivery.

## Important behavior
- Checkout is idempotent per customer and key. A replay returns the existing order and rotates the unverified handover code instead of creating another order.
- Customer funds for store orders are transferred directly to the merchant; the API does not collect or hold them.
- Order status updates cannot be performed by direct table update grants.
- No endpoint marks a payment as verified without the merchant/owner workflow; that workflow is the next implementation slice.

## Not yet implemented
Merchant order-board UI, courier offer acceptance/dispatch, GPS streaming, public family tracking, errand checkout, refunds, bank reconciliation, chat, AI and WhatsApp are not live.
