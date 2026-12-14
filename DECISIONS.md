# Mishwar — Engineering Decisions

## Product contract
The authoritative product brief is `Mishwar_Build_Prompt.md` supplied by the owner. Arabic-first RTL, Cairo typography, integer SDG, five interfaces, and no fabricated live behavior are mandatory.

## 2026-12-14 — Repository baseline and foundation
1. The original repository was a static Vite/PWA shell with no API, database, authentication, or automated tests.
2. Keep the current PWA shell while building the backend in independently verifiable slices.
3. Use Supabase Postgres/Auth/RLS for the hosted backend, pending owner selection of the organization for a new, separate Mishwar project. Existing Jo0oki, Super and ZOL Food projects must not be repurposed.
4. The initial SQL schema is written but has **not** been applied to a hosted database. Never report it as live until a fresh project confirms the migration.
5. Demo seed merchants and products are marked `is_demo=true`; public catalog RLS must exclude them.
6. Store orders transfer customer funds directly to the merchant. Errands and family orders are separate payment flows. The platform must not claim to hold customer funds for store orders.
7. All monetary fields use integer SDG. Delivery pricing is deterministic and shared in `src/domain/pricing.js`; the courier share is frozen in the order.
8. Order status changes must be server-side, optimistic-lock guarded, actor-authorized, and appended to the event timeline. Delivery requires verified one-time handover.
9. Owner authorization uses trusted `app_metadata` only. User-editable `user_metadata` must never grant privileges.
10. No paid integrations, API credentials, or live financial actions are enabled.

## Current verified scope
- Delivery band calculations and order transition rules have automated Node tests.
- SQL schema, RLS, private transition functions, seed data and API foundation are being added in source control.
- A real database, owner MFA enrollment, WhatsApp verification, maps, storage, realtime and financial processing remain unconfigured/unverified.

## Next gates
1. Apply and validate schema on a new Mishwar database; run Supabase security/performance advisors.
2. Complete owner MFA, phone verification, sessions, RBAC and audit enforcement.
3. Complete catalog, merchant onboarding, order creation, receipts and merchant order board.
4. Complete courier device binding, dispatch, location freshness, QR/OTP handover.
5. Complete double-entry ledger, daily close, statements, payouts, anti-fraud and reconciliation.
6. Complete support desks, guarded AI, WhatsApp, errands, family orders, promotions.
7. Run five-role Playwright journeys at 390px and 1280px, security, accessibility, performance and backup/restore checks.

8. Delivery-fee share is frozen per order using the owner's configured distance bands; supplied defaults are courier/platform 40/60 up to 5 km, 50/50 above 5 through 12 km, and 60/40 above 12 km. Tips are 100% courier payable. The delivery ledger posts STORE_RECEIVABLE debit, PLATFORM_DELIVERY_SHARE credit and COURIER_PAYABLE credit when an order is delivered. Customer transfers directly to merchant, so the merchant receivable remains outstanding until settlement.

## 2026-12-14 — Operational slices added
11. Customer browser flow now supports authentication screens, catalog/store product browsing, one-store cart, saved addresses, checkout, order details and private receipt upload. This remains inactive until the separate Supabase project is connected.
12. Merchant portal now supports owned-store order review, signed receipt previews, payment approval/rejection and bank-transfer profile maintenance; owner approval is required after bank-detail edits.
13. Courier portal supports approval-aware availability, manual GPS updates, 60-second dispatch offers, accept/decline, earnings view and emergency incident creation. Emergency reports queue for admin review only.
14. Admin portal supports overview metrics, courier list, ready-order dispatch, incident queue and merchant bank-profile approvals.
15. At delivery, the database posts a balanced double-entry journal: STORE_RECEIVABLE debit for delivery fee plus tip, PLATFORM_DELIVERY_SHARE credit for the platform's distance-banded share, and COURIER_PAYABLE credit for the courier's distance-banded share plus 100% of tip. No cash is represented as received until settlement is recorded.
16. CI runs Node tests/build, Deno Edge Function type-check, applies the schema to isolated PostgreSQL and runs RLS/order/payment/dispatch/ledger smoke tests. Hosted Supabase remains unprovisioned.
