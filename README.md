# Mishwar | مشوار

**مشوارك علينا** — a Sudan-focused, Arabic-first, multi-vertical delivery platform.

## Entry points
- Customer PWA: `/customer`
- Courier portal: `/courier`
- Merchant portal: `/merchant`
- Owner/admin console: `/admin`
- Public tracking shell: `/track`

## Implemented in source control
- Arabic-first responsive PWA shell, route-based customer/courier/merchant/admin screens.
- Supabase Auth sign-in/sign-up screens and refreshable browser sessions.
- Catalog browsing, one-merchant cart, address entry, server-priced order creation and idempotency.
- Verified merchant bank-transfer profile snapshot, private receipt upload, SHA-256/transaction-reference duplicate checks, fraud strikes, merchant payment review and owner approval.
- Central manual dispatch offers with a 60-second expiry, courier accept/decline, online/offline status, manual GPS point updates and emergency incident queue.
- Guarded order state transitions and one-time four-digit delivery handover.
- Double-entry delivery ledger posting on delivery: store receivable debit, distance-banded courier/platform shares (40/60 up to 5 km, 50/50 above 5 through 12 km, 60/40 above 12 km), and tip credited 100% to the courier.
- PostgreSQL schema, RLS, private functions, API Edge Function, local seed data and CI integration tests.

## Deployment status
**Not yet production-operational.** Source code and the Vercel PWA are deployed, and the database migration is exercised in an isolated PostgreSQL CI environment. No separate Mishwar Supabase project is provisioned or connected yet. Therefore authentication, checkout, receipts, dispatch, GPS, payment verification and accounting are not live on the public site until the new Supabase project is created, the migration is applied, the Edge Function is deployed and Vercel runtime variables are configured.

The public UI must not imply that sample merchants, prices, orders, maps or tracking positions are real. Demo seed merchants/products are marked `is_demo=true` and excluded from the public catalog.

## Local development
Requirements: Node.js 22+ and npm.

```bash
npm install
npm test
npm run build
npm run dev
```

## Database setup — separate Mishwar project only
1. Provision a new Supabase project named Mishwar in the owner's organization. Do not repurpose Jo0oki, Super or ZOL Food projects.
2. Apply every `supabase/migrations/*.sql` file in filename order (the initial schema followed by incremental migrations).
3. For local development only, run `supabase/seed.sql`.
4. Deploy `supabase/functions/mishwar-api`.
5. Configure Vercel environment variables: `MISHWAR_SUPABASE_URL` and `MISHWAR_SUPABASE_PUBLISHABLE_KEY`. Never place a service-role/secret key in the browser.
6. Bootstrap the owner through a trusted administrative process, enroll MFA and assign only server-controlled `app_metadata` roles.

## Important operational rules
- Customer transfers store-order funds directly to the merchant. The platform does not claim to collect or hold those funds.
- Courier/platform delivery-fee shares follow the specification's distance bands (40/60, 50/50, 60/40) and are frozen per order. Tips are 100% for the courier. The delivery ledger records a merchant receivable until the merchant settles it.
- No COD, card gateway, Bankak API, WhatsApp Business API, map/routing provider, AI model or paid service is assumed.
- Courier location updates are manual in this milestone; no background tracking is claimed.
- Emergency reports enter the Mishwar admin incident queue; they do not call public emergency services.
- Never expose service-role keys, receipt paths, identity documents or customer data in public pages.

## Remaining before launch
Owner MFA and phone verification provider, merchant/courier onboarding and approvals, staff permission UI, QR handover display/scan, live tracking/realtime, merchant settlements, driver payout execution, reconciliation, refunds/disputes, map selection/routing, support/chat, AI Office, WhatsApp integration, public tracking, accessibility/performance/security review and full multi-role browser journeys.
