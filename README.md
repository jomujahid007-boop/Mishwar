# Mishwar | مشوار

**مشوارك علينا** — a Sudan-focused, Arabic-first multi-vertical delivery platform.

## Interfaces
- Customer PWA: `/customer`
- Courier PWA: `/courier`
- Merchant portal: `/merchant`
- Owner/admin console: `/admin`
- Public tracking: `/track`

## Engineering status
The repository contains the visual PWA shell plus the first backend foundation slice:
- PostgreSQL schema and row-level security migration under `supabase/migrations`.
- Local-only demo seed data under `supabase/seed.sql` (all demo stores/products are marked `is_demo=true` and excluded from public catalog policies).
- Shared, pure delivery-pricing and order-state domain modules under `src/domain`.
- Automated Node test suite and GitHub Actions build/test workflow.

**This is not yet a production-operational delivery service.** No Mishwar Supabase project has been provisioned or connected. Authentication screens, order creation, payment verification, dispatch, GPS, live chat, WhatsApp reverse verification, ledger posting and public tracking still require their subsequent implementation and environment setup. The app must not display demo seed rows as real merchants.

## Local development
Requirements: Node.js 22+ and npm.

```bash
npm install
npm test
npm run build
npm run dev
```

## Database setup (new Mishwar project only)
1. Create a separate Supabase project named Mishwar in the owner's chosen organization; do not reuse Jo0oki, Super or ZOL Food projects.
2. Apply `supabase/migrations/20261214000100_initial_schema.sql`.
3. For local development only, run `supabase/seed.sql`.
4. Deploy `supabase/functions/mishwar-api`.
5. Configure Vercel environment variables only after the new project exists: `MISHWAR_SUPABASE_URL` and `MISHWAR_SUPABASE_PUBLISHABLE_KEY`. Never place a service-role/secret key in the browser.
6. Bootstrap the owner through a trusted administrative process; never assign the owner role from user-editable metadata.

The first database migration uses Supabase Auth identities, Postgres RLS, append-only audit/order/ledger records, guarded optimistic order transitions, and a one-time delivery handover code. Review and test the migration against a disposable project before production data is introduced.

## Cost and secrets
No paid provider, API, subscription, or infrastructure is enabled by this repository. WhatsApp Cloud API, map/routing provider, AI model provider, storage and SMS fallback remain disabled until their availability and costs are explicitly approved. Secrets must be stored in Vercel/Supabase environment settings, never committed.
