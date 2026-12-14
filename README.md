# Mishwar | مشوار

**مشوارك علينا** — Arabic-first multi-vertical delivery platform for Sudan.

## Interface routes
- Customer: `/customer`
- Courier: `/courier`
- Merchant: `/merchant`
- Admin: `/admin`
- Public tracking: `/track`

## Current status
This is the initial responsive PWA interface foundation. It is **not yet a production delivery service**. Authentication, PostgreSQL persistence, dispatch, live GPS, payment verification, accounting ledger, WhatsApp verification, chat, real order execution and public tracking are not connected. The interface deliberately displays unavailable data rather than fabricated operational results.

## Local setup
Requires Node.js 22+ and npm.

```bash
npm install
npm run dev
npm run build
npm run preview
```

No secrets or paid third-party services are required for this interface foundation. Future service credentials must be environment variables only.
