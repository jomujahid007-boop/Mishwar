# Mishwar — Engineering Decisions

## 2026-12-14 — Foundation
1. The repository was empty except for a minimal README; implementation starts from a clean Vite application.
2. One installable PWA shell serves distinct route entry points for customer, courier, merchant, admin and public tracking.
3. Arabic and RTL are the default. Cairo is the brand typeface. The interface uses the specified Mishwar palette and distinct courier, merchant and admin accents.
4. This milestone is explicitly a UI foundation. Authentication, database persistence, dispatch, GPS, payments, ledger, chat, WhatsApp and AI are not connected; the interface must never imply otherwise.
5. Money remains integer SDG and must be enforced server-side. No financial calculations or persistence are implemented in this milestone.
6. The service worker caches only the public app shell. Private identity, prescription, receipt and customer records must never be cached publicly.
7. No paid integrations or external credentials are enabled in this milestone.

## Next implementation gates
- Fastify API, PostgreSQL migrations, Zod validation, sessions, owner TOTP MFA, RBAC and immutable audit log.
- Catalog, cart, order state machine, receipt evidence and merchant order board.
- Courier device binding, GPS freshness, dispatch offers and QR handover.
- Double-entry ledger, daily settlement, reconciliation and anti-fraud.
- Guarded AI support, human escalation, WhatsApp Cloud API, errands and family orders.
