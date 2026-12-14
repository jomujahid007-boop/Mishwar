# Mishwar Architecture and Build Plan

## System diagram

```text
Customer PWA ─┐
Courier PWA ──┤
Merchant PWA ─┼── HTTPS / Supabase Auth JWT ── Edge API
Admin Console ┤                                  │
Public Track ─┘                                  ├── Postgres + RLS
                                                 ├── Private Storage
                                                 ├── Realtime / SSE fallback
                                                 └── Persisted jobs
                                                       │
                                              WhatsApp / Maps / AI
                                              (feature-flagged; disabled
                                               until approved/configured)
```

## Data domains
- Identity: auth.users, profiles, owner_auth, staff_permissions, staff_cities, staff_desks.
- Geography/catalog: cities, stores, store_hours, categories, products, option_groups, options, addresses.
- Fulfilment: orders, order_items, order_events, courier_profiles, courier_devices, courier_locations, offers, receipts.
- Finance: ledger_accounts, ledger_journals, ledger_lines, statements, statement_payments, payouts, deposits, refunds, reconciliations.
- Trust/support: fraud_events, ratings, chat_threads, chat_messages, support_tickets, disputes, dispute_events, complaints.
- Growth/operations: promos, ad_campaigns, badges, loyalty_ledger, notifications, push_subscriptions, settings, audit_logs, jobs, files.

All money columns are integer SDG. Receipts, identity documents, prescriptions and delivery proofs use private storage paths only.

## Order state machine

```text
PLACED ── payment verified ──> ACCEPTED ──> PREPARING ──> READY
  │                               │                         │
  ├──> REJECTED                   └──> CANCELLED             v
  ├──> CANCELLED                                          ASSIGNED
  └──> EXPIRED                                               │
                                                            v
                                                        PICKED_UP
                                                            │
                                                            v
                                                       ON_THE_WAY
                                                            │
                                               verified QR / 4-digit code
                                                            v
                                                        DELIVERED
```

Each transition must compare the expected current status, validate the actor's role and scope, and append an immutable event in the same transaction. A failed or stale transition is rejected. The handover code is hashed at rest, has a limited attempt count, and must be verified before DELIVERED.

## Build phases
1. Foundation: database migrations, owner MFA, authentication, RBAC, audit, design system, PWA.
2. Catalog and ordering: cities, stores, products, cart, checkout, receipt evidence, merchant board.
3. Courier and dispatch: onboarding, one-device binding, expiring offers, GPS, tracking, QR.
4. Pricing and finance: distance pricing, frozen shares, ledger, daily close, payouts, fraud, reconciliation.
5. Support: conversations, human desks, guarded AI, disputes, WhatsApp and SLA.
6. Errands and family orders with public tracking.
7. Growth: ads, badges, promos, loyalty and referrals.
8. Hardening: security, accessibility, performance, backup/restore and five full browser journeys.

## Deployment truth
The migration and seed are repository artifacts until applied to a separately provisioned Mishwar Supabase project. A Vercel deployment alone does not create an operational backend.
