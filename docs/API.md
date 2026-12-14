# API Reference — Mishwar

Base path: Supabase Edge Functions, `/functions/v1/mishwar-api`.

All protected routes require `Authorization: Bearer <Supabase access token>`. The publishable key is sent in `apikey`; service-role keys are never sent to browsers.

## Implemented in this milestone
- `GET /health` — function/database readiness.
- `GET /catalog/stores?city_id=<uuid>&vertical=<restaurant|pharmacy|supermarket>` — approved, open, non-demo stores only; public RLS applies.
- `GET /me` — authenticated profile for the current JWT identity.

## Not yet implemented
Order creation, payment evidence, merchant order actions, courier offers, location updates, QR verification, public tracking, ledger, chat and AI endpoints are not live. They must not be represented as successful operations until implemented and tested.
