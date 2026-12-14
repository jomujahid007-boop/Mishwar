# BUILD PROMPT — "Mishwar | مشوار" Multi-Vertical On-Demand Delivery Platform (Sudan)

> Paste this whole document into the AI builder as one message.
> Role for the AI: you are a principal full-stack engineer and product architect. Build a production-grade system,
> not a demo. Where this spec is silent, choose the simplest robust option and record the decision in `DECISIONS.md`.

---

## 0. How to work (read first)

1. **Plan before code.** Start by printing: (a) the architecture diagram as text, (b) the data model, (c) the
   order state machine, (d) the build phases in section 18. Then build phase by phase.
2. **Every phase ends green:** it compiles, has automated tests, and seeds demo data that exercises the feature.
3. **Never fake behaviour.** No mocked payments shown as "paid", no simulated chat replies, no placeholder screens
   in the delivered phases. If an external service is missing (WhatsApp, maps, AI), degrade gracefully and say so in
   the UI.
4. **Secrets only from environment variables.** Never hard-code keys, tokens, passwords or account numbers.
5. **Arabic first.** All user-facing text is Arabic (Sudanese-friendly, simple), RTL layout, with an English toggle.
6. **Money is integers** in Sudanese pounds (SDG). No floats for money anywhere.

---

## 1. Product summary

**Mishwar** connects customers with restaurants, pharmacies and supermarkets in Sudanese cities, and with
couriers who deliver on motorbikes. It also offers:
- **«وصّلها لي» (errands):** send any small item from point A to point B.
- **«اطلب لأهلك» (order for family):** Sudanese abroad order for relatives inside Sudan and get a live tracking link.

Five interfaces, one backend:

| Interface | Users | Device |
| --- | --- | --- |
| Customer app | buyers, senders abroad | phone (PWA, installable) |
| Courier app | delivery riders | phone, **one bound device per courier** |
| Merchant app | restaurant / pharmacy / supermarket owners | phone + tablet |
| Admin console | the owner (general manager) + approved staff | laptop + phone |
| Public tracking page | the recipient of a gift / family order | any browser, no login |

---

## 2. Brand & design system (use exactly)

- **Name:** Mishwar — مشوار. Tagline: «مشوارك علينا» ("your errand is on us").
- **Logo concept:** a rounded location pin whose tail turns into a short road line; geometric, single colour.
- **Typeface:** "Cairo" (Arabic + Latin), weights 400/600/800. Numbers use tabular figures.
- **Base palette**
  - Primary — Nile Teal `#0E7C7B`
  - Accent — Saffron `#F2A93B`
  - Ink — `#13232F`
  - Surface — `#F7F5F0` (light) / `#0F1A22` (dark)
  - Success `#2E9E5B` · Warning `#E8A317` · Danger `#D64545` · Info `#2F6FD6`
- **Each interface has its own accent (same logo, recoloured):**
  - Customer: Nile Teal `#0E7C7B`
  - Courier: Saffron `#F2A93B` on Ink
  - Merchant: Indigo `#4B4FC4`
  - Admin: Ink `#13232F` with Teal highlights
- **Light and dark mode** on every screen (system default + manual toggle, remembered).
- **Layout:** 8-pt spacing grid, 14 px radius cards, soft shadows, 44 px minimum tap targets, bottom navigation
  on phones, side navigation on laptops. Respect safe areas.
- **Accessibility:** WCAG 2.2 AA contrast, visible focus rings, screen-reader labels in Arabic, no meaning by colour
  alone, reduced-motion support.
- **Tone:** warm, short, Sudanese-friendly Arabic («طلبك في الطريق 🛵», «تمام، استلمنا التحويل»).

---

## 3. Recommended stack (you may justify alternatives in DECISIONS.md)

- **Backend:** Node.js 22 (TypeScript) + Fastify, PostgreSQL 16 (or SQLite in single-server mode), Drizzle/Prisma
  migrations, Zod validation on every input.
- **Realtime:** Server-Sent Events (one stream per signed-in user), with polling fallback.
- **Frontend:** one codebase per interface (React + Vite or SvelteKit), PWA with service worker, offline shell, and a
  "new version available" auto-refresh.
- **Files:** private object storage (S3-compatible) for receipts, IDs, prescriptions; signed short-lived URLs.
- **Jobs:** an in-process scheduler with a persisted job table (daily close, reminders, SLA alerts).
- **Tests:** unit + API integration + a browser journey per interface (Playwright), mobile 390 px and laptop 1280 px.

---

## 4. Roles & permissions (RBAC)

- **Owner (general manager):** everything. Signs in with email + password + **TOTP MFA**; recovery codes; known
  devices; sensitive actions require re-entering credentials within the last 10 minutes ("fresh auth").
- **Staff / supervisors:** created or approved **only by the owner**. Permissions are a matrix
  (view / manage) per area: cities, merchants, couriers, finance, orders, content. Each staff member can also be
  limited to specific cities. Withdrawing approval signs them out of every device immediately.
- **Merchant, Courier, Customer:** phone number + password, phone verified by WhatsApp (section 12).
- Every privileged action writes an **immutable audit log** (actor, action, target, before/after, IP, time).

---

## 5. Customer app

- **Home:** city selector, search (Arabic normalisation: أ/إ/آ→ا، ة→ه، ى→ي), verticals (مطاعم، صيدليات، سوبرماركت),
  banners, featured and verified stores, "open now" filter, ETA and delivery price shown on every store card.
- **Store page:** menu by category, product options (required/optional groups, min/max), exclusions, notes,
  out-of-stock handling, store hours with weekly schedule and holidays, "opens at …" when closed.
- **Pharmacy:** prescription upload is mandatory for Rx items; the pharmacist can approve, reject or ask a question.
- **Cart & checkout:** one store per cart, minimum order per city/store, address from map pin (reverse-geocoded;
  the customer only adds building/floor details), tip, promo code, loyalty points, price breakdown, ETA.
- **Payment (launch model): bank transfer directly to the store** (section 9). Customer uploads the receipt and the
  transaction reference; the store confirms. Cash on delivery is a later feature behind a flag.
- **Live tracking:** status timeline, courier on the map, courier name/rating, call/WhatsApp masked buttons.
- **Delivery handover by QR:** the order screen shows a QR + 4-digit code. The courier can mark "Delivered" only
  after scanning it (or typing the code). The customer is warned never to share it before receiving the order.
- **«اطلب لأهلك»:** sender with a non-Sudanese number orders for a recipient (name, phone, address, gift note).
  Prices also shown approximately in the sender's currency. A **5% abroad service fee**. The recipient gets a public
  tracking link that holds the handover QR. Delivery photo is shared with the sender.
- **«وصّلها لي» errands:** pickup + drop-off pins, item description, size (small/medium/large multiplier), price
  quote, payment to the platform's account (section 9).
- **After delivery:** rate store and courier separately, re-order, complaints from the order page.
- **Account:** addresses, notifications, language, theme, **delete my account** (erases personal data, keeps
  anonymised financial records, frees the phone number).

---

## 6. Merchant app

- Onboarding: vertical, store name, city, map location, hours, logo/cover, owner ID, trade licence (pharmacies:
  pharmacy licence + pharmacist), bank account for customer transfers. Status: pending → approved / rejected.
- **Registration fee** set by the owner, with owner-issued coupon codes (e.g. 3 free months).
- **Live order board** with sound alerts: new → accept (with prep time) / reject (reason) → preparing → ready.
  Auto-reject after N minutes without response (setting). Payment check: "receipt received / not received".
- Menu manager: categories, products, photos, option groups, stock toggles, bulk price edit.
- Pause store, busy mode (+prep time), holiday until date.
- Finance: daily statement, amount due to the platform, upload transfer receipt + invoice, history, disputes.
- Promotions shop (section 14). Support chat (section 11).

---

## 7. Courier app

- Onboarding: ID, licence, vehicle type and plate, photo, payout method (bank/wallet + account name).
- **One device only:** the account is bound to its first phone; a new phone needs admin approval and logs the
  old one out.
- Online/offline + shifts. Location sent every 15 s while online (stale GPS > 3 min = not eligible).
- **Offers:** one courier at a time, **60-second accept window**, nearest eligible first; shows pickup distance,
  trip distance, payout and payment note. Declines/timeouts move to the next courier; if no one accepts for 10 min the
  admins are alerted.
- Job flow: arrived at store → picked up → on the way → **scan QR** → delivered (optional proof photo).
- Earnings: per order, per day, tips (100% to courier), daily payout status ("transfer sent, ref …"),
  "I didn't receive it" button.

---

## 8. Delivery pricing (configurable by the owner only)

**Distance** = straight-line km × 1.3 road factor (or a routing API when configured), rounded to 0.1 km.

**Customer price by distance band (SDG):**

| Distance | Fee |
| --- | --- |
| ≤ 3 km | 10,000 |
| > 3 – 5 km | 15,000 |
| > 5 – 8 km | 22,000 |
| > 8 – 12 km | 27,000 |
| > 12 – 15 km | 32,000 |
| > 15 km | 32,000 + 3,000 per extra km (rounded up) |

**Courier share of the delivery fee grows with distance** (so long trips stay worth it after fuel):

| Distance | Courier | Platform |
| --- | --- | --- |
| ≤ 5 km | 40% | 60% |
| > 5 – 12 km | 50% | 50% |
| > 12 km | 60% | 40% |

Rules:
- The courier % is **frozen on the order when it is placed**; later changes affect new orders only.
- **Busy-time surcharge** (night, lunch, dinner, and a manual per-city surge with reason + expiry, e.g. rain).
  Highest applicable rule wins; the customer sees the reason before ordering.
- Max delivery distance setting (default 25 km); errands have their own max (40 km).
- Store-funded "free delivery" campaigns: the store pays the fee instead of the customer; the courier still earns.
- Admin screen shows a live example table: distance → customer pays → courier gets → platform keeps.

---

## 9. Money model, ledger and daily settlement

**Flow of funds at launch (no wallet, the platform never holds customers' money for store orders):**
1. Customer transfers *items + delivery fee + tip* directly to the **store's** bank account.
2. Store keeps the item value; owes the platform the delivery fee (+ any promotion fees).
3. Platform pays the courier his share + tips **every day**, even if a store is late (the platform recovers later).
4. Errands and abroad orders are paid to the **platform's single official bank account**.

**Double-entry ledger** (mandatory): every money event is a balanced journal (debits = credits), idempotent by
(type, reference). Accounts at least: STORE_RECEIVABLE, COURIER_PAYABLE, PLATFORM_BANK, PLATFORM_DELIVERY_SHARE,
PLATFORM_FEES, STORE_DEPOSITS, REFUNDS_PAYABLE. A nightly integrity check proves the books balance.

**Daily close at 01:00 Sudan time (UTC+2):** generate each store's statement and each courier's payout batch.
Stores must pay by transfer with receipt + invoice; finance marks received / not received / rejected.

**Store payment discipline:** reminder every 20 min after the close; a **red point** if unpaid 6 h after the close
(countdown shown to the store); store paused after 24 h unpaid; 5 red points → suspended until a fine set by the
owner is paid (points then reset); more than 15 points in history → removed.

**Optional security deposit** per store (owner decides who must keep one); overdue statements are paid from it first.

**Refunds:** decided by disputes (section 11); the store refunds the customer and uploads proof, or the platform
refunds on the store's behalf and bills the store.

**Bank reconciliation:** admin uploads the bank statement (.xlsx/.csv); the system matches references and amounts
to expected transfers and lists the unmatched.

---

## 10. Anti-fraud

- Every uploaded receipt: perceptual hash + transaction reference + amount stored; **a reused or duplicated
  receipt/reference is rejected** with a clear ⛔ warning, and counts as a strike.
- 3 strikes → account blocked until it contacts management; contact attempts alert the owner.
- Rate limits on auth, OTP, chat and uploads; device and IP anomaly logging; courier one-device rule.

---

## 11. Support: AI employees + human desks

**AI employees** (each with a name, desk, avatar and a narrow job). Reception routes; departments answer.

| AI employee | Desk |
| --- | --- |
| Hiba — هبة | Reception & customer care |
| Yasir — ياسر | Complaints & disputes |
| Amna — آمنة | Finance (statements, payouts, refunds) |
| Lina — لينا | Store relations & onboarding |
| Osman — عثمان | Courier operations |
| Rana — رنا | Marketing & ads |

Rules:
- Answers come **only from verified live data** (order facts, policies, price list) passed in the prompt. A
  reply that invents numbers, phone numbers, links or promises money/compensation is **blocked** before sending.
- Instant rule-based answers first (order status, fees, cities, hours), AI second, safe fallback menu third.
- Address everyone by their registered name (stores by store name).
- Free LLM providers first (e.g. Gemini → Groq) with automatic failover; daily quota awareness.

**Escalation ladder:**
1. AI employee of the department.
2. **Human desk:** the owner assigns each staff member one or more AI desks (and cities). Cases that need a human,
   or a person asking for «الإدارة», go to the **least-busy human of that desk**.
3. **Management (owner):** if no human desk exists, or the person asks for management again while with a human.
- A staff member sees only conversations routed to them; the owner sees everything.
- SLA: no human reply in 15 min → reminder to the assignee and the owner.
- Closing a conversation archives it for all parties; the person starts fresh; only management can reopen.

**Disputes (mediation):** complaint → AI investigates the order record → asks the other party (store/courier) for
their side → proposes a remedy within policy (refund only if not delivered/totally damaged, otherwise replacement or
missing items) → if the customer was right, a 10% thank-you coupon. A joint 3-way room exists for hard cases.
Repeated proven faults give the store/courier penalties.

**Channels:** in-app chat for all roles + the official WhatsApp Business (Cloud API) number running the same
assistants and the same escalation ladder.

---

## 12. Verification & notifications

- **Phone verification by reverse WhatsApp:** the app shows a code; the user sends it to the official number from
  their own WhatsApp; the webhook verifies the sender = the claimed phone. (Fallback: SMS provider via flag.)
- Password reset by WhatsApp from the account's own number (hashed one-time links).
- Web push + in-app notification centre + SSE live updates; WhatsApp only for important events and inside the
  24-hour customer-service window.

---

## 13. Admin console (owner + staff)

- **Overview:** live orders, couriers online by city, revenue today, alerts (unpaid statements, stuck orders,
  pending approvals, waiting chats) with one-tap actions.
- **Orders:** live board, filters, timeline, intervene (reassign courier, cancel with reason), stuck-order alerts.
- **Approvals:** merchants and couriers with document viewer.
- **Phone book:** three tabs — customers, couriers, stores (each listed by the name the app knows them by), search by
  name or number, details, and per-number actions: activate / suspend (reason) / re-enable / delete (owner only).
- **Cities & zones:** active cities, minimum order, cash cap, map centre.
- **Pricing:** distance bands, courier share bands, surcharges (section 8).
- **Finance:** statements, payouts, deposits, refunds, reconciliation, ledger explorer, integrity check, exports.
- **Support:** chats, WhatsApp tickets, disputes, complaints.
- **Content:** banners, featured slots, promo codes, loyalty settings.
- **Staff & security:** RBAC matrix, city scopes, desk assignment, owner approval, sessions, audit log, backups.
- **AI office:** live view of the AI employees, their tasks and replies, a training bank of approved answers,
  and a nightly self-exam (100+ realistic questions) with a score.

---

## 14. Growth & revenue

- Store promotion packages (weekly / monthly, auto-renew, 3-month discount), limited booked slots
  (home banner, top of category), pay-on-results (per delivered order from the promotion).
- **Verified store badge** (paid monthly; beautiful, distinctive mark); the top package includes it free for 1 month.
- Season pricing for ads (Ramadan, Eid, salary week). Sponsor contracts for non-store brands.
- Each vertical sees promotion wording in its own language (restaurant vs pharmacy vs supermarket).
- Loyalty points per SDG spent, referral codes, first-order coupon.

---

## 15. Data model (minimum)

users, sessions, owner_auth, staff_permissions, staff_cities, staff_desks, cities, stores, store_hours,
categories, products, option_groups, options, addresses, orders, order_items, order_events (append-only timeline),
courier_profiles, courier_devices, courier_locations (rolling), offers, ratings, receipts (hash, ref, amount),
fraud_events, ledger_journals, ledger_lines, statements, statement_payments, payouts, deposits, refunds,
reconciliations, chat_threads, chat_messages, support_tickets, disputes, dispute_events, complaints, promos,
ad_campaigns, badges, loyalty_ledger, notifications, push_subscriptions, settings (typed JSON), audit_logs,
jobs, files.

**Order state machine (enforced server-side, every transition logged with actor):**
`PLACED → (payment check) → ACCEPTED → PREPARING → READY → ASSIGNED → PICKED_UP → ON_THE_WAY → DELIVERED`
with terminal branches `REJECTED`, `CANCELLED`, `EXPIRED`, and a `needs_review` flag for anomalies.
Transitions use optimistic locking (`WHERE status = :expected`) so two actors can never both win.

---

## 16. Non-functional requirements

- **Security:** strict CSP, HttpOnly secure cookies for admin sessions, bearer tokens for mobile, bcrypt/argon2
  passwords, CSRF protection, input validation on every route, file type/size checks, private files never public.
- **Reliability:** idempotency keys on every POST that moves money or creates orders; retries with backoff on
  external calls; graceful degradation when AI/WhatsApp/maps are down.
- **Performance:** first load < 2.5 s on 3G for the customer app; API p95 < 300 ms; images resized and lazy-loaded.
- **Backups:** daily database snapshot + weekly encrypted off-site copy to the owner's email; one-click restore.
- **Observability:** structured logs, request IDs, error tracker hook, health endpoint, admin "system status" page.
- **Privacy:** data minimisation, account deletion, retention policy for receipts (e.g. 180 days), terms and privacy
  pages in Arabic.
- **Localisation:** Arabic default, English toggle, Sudan time zone, SDG formatting with thousands separators.

---

## 17. Professional touches (implement)

1. **Smart ETA** learned from each store's real prep times and each city's real ride speeds.
2. **Batching:** offer a second nearby order to a courier already heading the same way (both customers consent).
3. **Store health score** (acceptance rate, prep accuracy, complaints) shown to the store with tips to improve.
4. **Courier fairness:** rotate offers so new couriers also get work; show "weekly earnings goal" progress.
5. **Weather-aware surge suggestion:** when many couriers go offline at once, suggest a surge to the owner (never auto).
6. **Owner morning brief:** a daily one-screen summary (orders, revenue, issues, AI exam score) at 08:00.
7. **Price-change safety:** any pricing/commission change shows a before/after preview and requires fresh auth.
8. **Low-data mode** for the customer app (no images, compressed map tiles).
9. **Empty states and skeletons** everywhere; every error message says what to do next, in Arabic.
10. **Feature flags** for COD, errands, abroad orders, ads, AI, so the owner can switch them off instantly.

---

## 18. Build phases & acceptance criteria

1. **Foundation:** repo, CI, migrations, auth (all roles, owner MFA), RBAC, audit log, design system, PWA shell.
   *Done when:* every role can sign in on phone and laptop; staff cannot open owner-only screens.
2. **Catalogue & ordering:** cities, stores, menus, cart, checkout, receipt upload, store order board, state machine.
   *Done when:* a full order runs end-to-end with the demo data and every transition is in the timeline.
3. **Couriers & dispatch:** onboarding, device binding, offers with 60 s window, live tracking, QR handover.
   *Done when:* delivery is impossible without the QR; a declined offer moves to the next courier.
4. **Pricing & money:** distance bands, courier share bands, surge, ledger, daily close, statements, payouts,
   discipline points, deposits, refunds, reconciliation, anti-fraud.
   *Done when:* the books balance after a simulated day of 200 orders; a reused receipt is rejected.
5. **Support:** in-app chat, AI employees with guarded replies, human desks, management escalation, disputes,
   WhatsApp channel, SLAs.
   *Done when:* a request for «الإدارة» reaches the right human, and a second request reaches the owner.
6. **Errands & abroad orders:** «وصّلها لي», «اطلب لأهلك», public tracking page.
7. **Growth:** promotions, verified badge, loyalty, referrals, banners.
8. **Hardening:** performance budget, accessibility audit, security review, backup/restore drill,
   Playwright journeys for all five interfaces at 390 px and 1280 px.

**Deliverables:** source code, `README.md` (setup, env vars, deploy), `DECISIONS.md`, API reference, seed script
with realistic Sudanese demo data (Khartoum, Omdurman, Bahri; stores, couriers, customers, orders), and a test
report.