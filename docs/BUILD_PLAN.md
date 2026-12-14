# SkillHive 2.0 — Build Plan

Source: *SkillHive 2.0 Upgrade Proposal* (PDF in repo root, and the Claude doc of the same name, Dec 4, 2026).
This plan turns that proposal into ordered, testable work. Where the proposal is silent, a default is chosen
and listed under **New questions** so you can overrule it.

---

## 1. Starting point

| Fact | Consequence |
| --- | --- |
| This repo (`SkillHive3.0`) is empty apart from the proposal PDF. | Greenfield build; nothing to migrate in place. |
| v1 lives at `github.com/carlkitt/SkillHive` (public). The MySQL dump is `database file/skillhivedb latest.sql` (66 KB, all 32 tables, plaintext passwords). | The importer reads that file. **The dump never gets committed here**; it goes in a git-ignored `backend/.local/`. |
| v1 assets worth keeping: `assets/images/` (logo, skillhive_logo, shop_items, vouchers, profile_icons). | Copied into `assets/` in Phase 0. |
| `c:\ariel\skillhive2.1` is a different, later project (topic pools, voting) on Express 4 + Mongo + Riverpod 3. | Reference only for patterns that already work on this PC: dio refresh interceptor, secure storage, Riverpod 3 notifiers, `mongodb-memory-server` tests, vendored icon font. |
| This PC has Node 24.19, Flutter 3.47.2 / Dart 3.13.2, Visual Studio 2026 (C++), Android SDK 37. No Docker, no local MongoDB, no Mac. | Unlike the proposal's caveat, **both Flutter apps can be compiled and tested here** on Windows. Android needs `flutter doctor --android-licenses` once. iOS builds need a Mac (see risks). |

**Do today (outside this repo):** regenerate the PayMongo secret key exposed in the v1 repo, and make
`carlkitt/SkillHive` private until 2.0 replaces it.

---

## 2. Decisions

### Adopted from the proposal (all are server settings, changeable without code)

| Setting | Value |
| --- | --- |
| Top-up rate | ₱100 = 95 Honey; ₱20–₱5,000 in ₱20 steps (₱20 → 19 Honey) |
| Cash-out rate / minimum | 1 Honey = ₱1.00; minimum 100 Honey; tutors only |
| Payout cutoff | Requests by Saturday 11:59 PM (Asia/Manila) are paid that Sunday; later ones roll a week |
| Vouchers | Funded by SkillHive: learner pays less, tutor earns full price |
| Learner cancellation | Full Honey refund ≥ 24 h before start; not offered after that |
| Fee on tutor earnings | None (income = 5% top-up margin) |
| Top-up expiry | 30 minutes awaiting GCash → expired |
| Video | LiveKit Cloud under our own Flutter call screen (self-hosting LiveKit needs open UDP ports on your router; Tailscale Funnel only carries HTTPS) |
| Old data | Import the v1 SQL dump; demo seed for development |
| Desktop | Windows for both apps |

### Questions found while planning

Bold = decided by you (Dec 4, 2026). The rest are defaults that get built unless you say otherwise.

| # | Question | Decision |
| --- | --- | --- |
| Q1 | Alerts when the app is **closed** (needs Firebase Cloud Messaging). | **Later**, after 2.0 ships. Until then, Socket.IO alerts reach the app while it's open. |
| Q2 | Tutor never presses **Go live**. | **Yes:** at slot end, the slot is cancelled and every learner is refunded automatically. |
| Q3 | Tutor goes live but never presses **End**. | **Yes:** auto-completed 2 h after the slot's end time; Honey released to the tutor. |
| Q4 | Can a tutor cash out Honey they **topped up** (not earned)? | **No:** only earned Honey is cashable (`wallet.cashable`); spending uses non-earned Honey first. |
| Q5 | Voucher on a refunded booking. | Default: returned to the learner's inventory. |
| Q6 | Referral code reward. | Default: recorded on the account; reward is a setting, default 0 points. |
| Q7 | "Unmute him" in calls: LiveKit can't force-unmute someone's mic (privacy). | Default: tutor taps → learner gets an "Unmute?" prompt. |
| Q8 | iOS needs a Mac + Apple developer account; iOS screen sharing needs a broadcast extension. | **Yes:** ship Android + Windows; keep iOS code compiling, ship iOS when a Mac is available. |
| Q9 | Where the API, database and uploads run. | **Your own PC as the server, reached through Tailscale, with MongoDB on that PC** (§3). |
| Q10 | Admin accounts: one role or several? | Default: one `admin` role; every admin action written to `auditLogs`. |
| Q11 | Admin API reachable **only inside your tailnet** (each admin PC runs Tailscale). | Default: yes (§3). |
| Q12 | Is the server a separate PC or this one, and which OS? | **A separate PC.** OS assumed Windows 10/11 (setup scripts are written for it); development happens on this PC. |
| Q13 | How many seats may a tutor open per slot? | **By tutor level, fewer for low levels:** levels 1–2 → 2 seats, 3–4 → 5, 5–6 → 10, 7+ → 20 (never more than 50). A setting: `SLOT_SEATS_BY_LEVEL=1:2,3:5,5:10,7:20`. |
| Q14 | How big can a video call be? | **At most 10 people, the tutor included**, so an online slot takes up to 9 learners. **Only face-to-face classes can have more** (up to the level limit). A setting: `VIDEO_CALL_MAX_PEOPLE=10`. Default: each slot is online or face to face; a face-to-face slot needs a venue (e.g. "Room 301, CCS Building"). |

---

## 3. Hosting: your PC + Tailscale

| Piece | How it runs on the server PC |
| --- | --- |
| MongoDB | MongoDB Community 8 as a Windows service, as a **single-node replica set** (`replSetName: rs0`; transactions need it), bound to `127.0.0.1`, auth on. Never reachable from the network. |
| API | Node 24 as a Windows service (NSSM, auto-start on boot) with two local listeners: public `127.0.0.1:4000`, admin `127.0.0.1:4001`. |
| Public access | **Tailscale Funnel** on 443 → `127.0.0.1:4000`. Gives `https://<pc-name>.<tailnet>.ts.net` with a valid certificate, so students' phones need no Tailscale and PayMongo can reach the webhook. Socket.IO runs over the same URL. |
| Admin access | **Tailscale Serve** (tailnet-only) → the admin listener (`127.0.0.1:4001`; on the server PC, port 4011 on both sides, since its 8443 is a public Funnel). Admin routes and admin sockets exist only on this listener, so the admin API can't be reached from the internet at all. |
| Uploads | A folder on the server's disk (e.g. `D:\SkillHive\uploads`), set in `.env`; images resized on upload. |
| Video | LiveKit Cloud (media doesn't pass through your PC or Funnel). |
| Backups | Nightly `mongodump` + copy of the uploads folder to a second drive or cloud folder (Task Scheduler), 14 days kept. |
| Dev vs prod | Development never touches the server's database: tests use in-memory MongoDB; local dev uses MongoDB on this PC (`skillhive_dev`). |

The apps' API URL is a build setting (`--dart-define=API_URL=…`), so renaming the PC or moving to your own
domain later needs a rebuild, not code changes.

---

## 4. Architecture and repository layout

```
SkillHive3.0/
├── lib/  android/  ios/  windows/  assets/  pubspec.yaml   SkillHive app (Flutter: Android, iOS, Windows)
├── admin_app/                                             Admin app (Flutter: Windows)
├── packages/skillhive_core/                               Shared Dart: theme, fonts, hex avatar, Honey widgets,
│                                                          API client (dio + token refresh), models, socket client
├── backend/
│   ├── src/config        env + business settings, validated with zod at startup (fails fast)
│   ├── src/db            one Mongoose connection; transaction helper
│   ├── src/models        26 Mongoose schemas
│   ├── src/modules       auth, users, registrations, catalog, tutor, bookings, cart, wallet,
│   │                     payments, cashouts, chat, notifications, gamification, reviews, live, admin,
│   │                     import (v1 dump), demo (seed)
│   ├── src/realtime      Socket.IO server, auth, rooms, emit helpers
│   ├── src/jobs          top-up expiry/reconcile, reminders, slot auto-close, Sunday summary
│   ├── src/scripts       seed-demo, import-v1, paymongo-webhook, create-admin, livekit-check
│   ├── deploy/windows/   server PC setup: mongod.cfg (replica set), NSSM service install,
│   │                     Tailscale Funnel/Serve commands, nightly backup task
│   ├── uploads/          avatars/, ids/, receipts/ in dev (git-ignored; paths stored in MongoDB)
│   ├── .local/           v1 SQL dump for the importer (git-ignored)
│   └── test/             unit + integration (real mongod via mongodb-memory-server replica set)
└── docs/                 this plan, setup guide, API notes
```

Changes from the proposal's layout: `packages/skillhive_core` is added, so both apps share the design system
and API client and can't drift apart; `docker-compose.yml` is replaced by `backend/deploy/windows/`, because
the server is your PC (§3).

Request flow: SkillHive app → `https://<pc-name>.<tailnet>.ts.net/api/v1` (Funnel) with a 15-min access token →
role check → zod validation → service → Mongoose. Admin app → the tailnet-only listener (Tailscale Serve on port 4011), which
serves `/api/v1/auth/*` and `/api/v1/admin/*`. Only the API talks to MongoDB, PayMongo and LiveKit's server
API, and only the API holds keys.

---

## 5. Stack

| Part | Choice |
| --- | --- |
| API | Node 24, TypeScript 6.0 (strict; 7.0 once typescript-eslint supports it), Express 5.3, Mongoose 9, Zod 4, jsonwebtoken, bcryptjs, helmet, cors, express-rate-limit, pino, multer, sharp (image resize), socket.io 4, livekit-server-sdk, croner (jobs), pdfkit + csv-stringify (reports) |
| API docs | OpenAPI generated from the zod schemas, served at `/api/v1/docs` |
| Tests | Vitest 5 + supertest + `MongoMemoryReplSet` (transactions need a replica set); started through `scripts/vitest.mjs`, which fixes the Windows `c:`/`C:` drive-letter clash that otherwise breaks every suite |
| Database | MongoDB Community 8 on the server PC, single-node replica set; the same setup on this PC for development |
| Hosting | Your PC: API as a Windows service (NSSM), Tailscale Funnel (public) + Serve (admin, tailnet-only) |
| Flutter | Flutter 3.47 / Dart 3.13, Riverpod 3, go_router, dio, flutter_secure_storage, socket_io_client, livekit_client, url_launcher, app_links (`skillhive://`), image_picker / file_picker, intl |
| Admin extras | fl_chart, local_notifier (Windows toasts), file_picker. data_table_2 was dropped in Phase 9: a small table widget of our own covers every list. Not window_manager: from 0.6 it compiles 366 C++ files through a native-assets hook on every build and test; the minimum window size is set in the Windows runner instead (Phase 9) |
| Fonts / icons | Bricolage Grotesque (titles, numbers) + Figtree (body), bundled TTFs; Lucide icons (vendored font if the package won't compile on 3.47, as happened with Phosphor in 2.1) |
| Colours | Honey `#F7A21B`, Propolis `#22180F`, Lavender `#6E5BD8`, Pollen `#FFE07A`, Cloud `#F4F4F8`, GCash blue `#0A6CFF` (top-up button only); dark mode from the same tokens |

---

## 6. Data model (27 collections)

| Collection | Key fields | Key indexes / rules |
| --- | --- | --- |
| `users` | studentId, username, passwordHash, name, email, college, course, year, roles[learner, tutor, admin], beeType, status, avatarPath, equipped{border,badge} (a copy of the item's name and image), wallet{balance, cashable, cashoutHeld}, points, pointsEarned (all-time, never falls), xp, level, sessionsAttended, tutorProfile{headline, skills, categories, ratingAvg, ratingCount, sessionsDone, gcash{number,name}, scheduleVersion}, tutorApplication{status, headline, skills, categories, about, review}, referral{code, referredBy}, tokenVersion (beeType is derived: tutor role = Forager Bee) | unique username, studentId, referral.code; balances `min: 0` |
| `registrations` | form fields, passwordHash, idPhotoPath, rosterMatches[{rosterId, score, reasons}], bestScore, status, reviewNote, batch | status + createdAt |
| `rosterStudents` | studentId, name, course, year, college, active | unique studentId; text on name |
| `reconciliationLogs` | registration, roster entry, action, score, admin | |
| `approvalBatches` | admin, registrations[], usersCreated[], undoneAt | last batch is undoable while its users have no activity |
| `auditLogs` | admin, action, target, before/after, ip | createdAt |
| `categories` | name, icon, color, sortOrder, active | |
| `featuredTutors` | category, tutor, sortOrder | auto-pick (rating × sessions) when none set |
| `sessions` | tutor, category, title, description, skills[], priceHoney, ratingAvg, ratingCount, completedCount, active, searchText | searchText = normalised title + skills + description + tutor name, matched by word parts ("calc" finds "Calculus"; a text index only matches whole words) |
| `slots` | session, tutor, startsAt, endsAt, topic, mode(online/face_to_face), venue (face to face only), capacity, bookedCount, status(scheduled/live/completed/cancelled), roomName, liveStartedAt, endedAt, reminderSentAt | tutor + startsAt (overlap check); `bookedCount ≤ capacity` enforced in the update filter |
| `bookings` | learner, slot, session, tutor, status(confirmed/completed/declined/cancelled), priceHoney, discountHoney, paidHoney, voucher{item, code}, escrow(held/released/refunded) | unique (slot, learner) for active bookings |
| `payments` | user, reference `TU-YYYYMMDD-XXXXXX`, pesoCentavos, honey, status(awaiting_gcash/honey_added/failed/expired), paymongo{intentId, paymentMethodId, paymentId, livemode}, checkoutUrl, expiresAt, lastCheckedAt | unique reference, unique paymongo.intentId |
| `honeyTransactions` | user, type, amount (signed change to balance), cashableDelta, heldDelta, balanceAfter, cashableAfter, heldAfter, ref{kind,id}, idempotencyKey, note, admin | unique idempotencyKey; user + createdAt |
| `cashouts` | tutor, honey, pesoCentavos, gcash{number,name}, payoutDate, status(requested/paid/rejected), gcashReference, receiptPath, rejectReason, paidBy | status + payoutDate |
| `carts` | user, items[{slot, voucherItem}] | unique user |
| `reviews` | booking, session, tutor, learner, rating, comment, helpful[userIds], helpfulCount | unique booking |
| `conversations` | type(direct/support), key (`direct:<a>:<b>` or `support:<user>`), participants[], lastMessage, unread{userId: n, support: n}, lastActivityAt | unique key (one chat per pair); participants + lastActivityAt |
| `messages` | conversation, sender, fromSupport, kind(text/session_request/system), body, sessionRequest{topic, preferredTime, status}, clientId, readBy[] | conversation + _id; unique (sender, clientId) for safe retries |
| `notifications` | user, type, title, body, data, readAt | user + _id; user + readAt |
| `announcements` | title, body, audience(all/learners/tutors), college, sentBy, recipientCount (added in Phase 7; each recipient gets a notification) | createdAt |
| `shopItems` | kind(border/badge/voucher), name, image, pricePoints, minLevel, voucher{percent or honey}, active | |
| `inventoryItems` | owner, item, kind, name, image, status(owned/used), usedOn, ownedKey | owner + status; unique ownedKey (a border or badge is owned once) |
| `missions` | key, title, period(daily/weekly), event, target, rewardPoints, rewardXp, audience(all/tutor), active | unique key |
| `missionProgress` | user, mission, periodKey, count, completedAt, claimedAt | unique (user, mission, periodKey) |
| `pointsLedger` | user, delta, reason, ref, balanceAfter, idempotencyKey | unique idempotencyKey; user + createdAt (feeds the monthly leaderboard) |
| `refreshTokens` | user, tokenHash, family, expiresAt, revokedAt, replacedBy | TTL on expiresAt |
| `webhookEvents` | provider, eventId, type, livemode, processedAt | unique (provider, eventId) |

~~A system user "SkillHive" holds the treasury side of the ledger.~~ Changed in Phase 3: there is no treasury
wallet document. Every ledger line says where Honey came from or went (`type`), so treasury figures (Honey
issued by top-ups against pesos received, voucher subsidies) are sums over the ledger. One shared treasury
document would have made every top-up in the system conflict with every other.

---

## 7. Money rules (the part that must never break)

1. Honey is a whole number. Pesos are stored as integer centavos.
2. Only `walletService` changes balances. Every change runs in a MongoDB transaction that also writes a
   `honeyTransactions` line with `balanceAfter`.
3. Debits are conditional (`wallet.balance >= amount` in the update filter). No match → transaction aborts
   → "You need N more Honey" with a top-up button.
4. **Top-up credited exactly once:** status guard `awaiting_gcash → honey_added`, plus unique
   `webhookEvents.eventId`, plus unique ledger key `topup:<paymentId>`. Webhook, reconcile job and the app's
   "check status" call all go through the same function.
5. **Booking = seat + Honey in one transaction:** increment `bookedCount` only if below capacity and the slot
   is still scheduled in the future → mark voucher used → debit learner → create booking with `escrow: held`.
   Any failure rolls all of it back.
6. **Escrow:** completed → tutor gets full `priceHoney` (learner's `paidHoney` + treasury's `discountHoney`),
   added to `balance` and `cashable`. Declined/cancelled → learner gets `paidHoney` back, voucher returned,
   seat freed.
7. **Cash-out:** request moves Honey from `balance`/`cashable` to `cashoutHeld`. Paid → held cleared, ledger
   line with GCash reference. Rejected → Honey returned with the reason.
8. **Payout date (Asia/Manila):** Mon–Sat request → that week's Sunday; Sunday request → next Sunday.
   "Mark as paid" is enabled from the payout date onward (late ones show as overdue).
9. Admin balance adjustments require a reason and write both an audit log and a ledger line.
10. A ledger audit (admin endpoint + nightly job) recomputes every wallet from its ledger and flags drift.

### PayMongo GCash flow
1. `POST /wallet/topups {pesos}` → validate amount → create `payments` row → PayMongo: create Payment Intent
   (amount in centavos, `payment_method_allowed: ["gcash"]`) → create `gcash` Payment Method → attach with
   `return_url = <API>/pay/return?ref=…` → return `{reference, checkoutUrl}`.
2. App opens `checkoutUrl` (Windows: system browser). Test mode shows Authorize / Fail.
3. `POST /webhooks/paymongo` at the Funnel URL (raw body): verify `Paymongo-Signature` (HMAC-SHA256 of `t.rawBody`, `te` in test,
   `li` in live) → record event → on `payment.paid` credit per rule 4; on `payment.failed` mark failed.
4. Socket `wallet:updated` + notification. `/pay/return` shows a short page that reopens `skillhive://wallet`.
5. Reconcile job asks PayMongo about top-ups awaiting > 2 min; expiry job expires them after 30 min.
   Local development works without a public URL because of this job.

---

## 8. API surface (`/api/v1`)

| Module | Endpoints |
| --- | --- |
| auth | `POST /auth/register` (multipart, optional ID photo) · `POST /auth/registration-status` (username + student ID in the body, so IDs stay out of URLs and logs) · `POST /auth/login` · `POST /auth/refresh` · `POST /auth/logout` · `POST /auth/change-password` |
| me | `GET/PATCH /me` · `POST /me/avatar` · `POST /me/apply-tutor` · `GET /users/lookup?q=` (add friend by ID, username or name; public fields only) |
| catalog | `GET /categories` · `GET /categories/:id/sessions` · `GET /featured-tutors` · `GET /search?q=` · `GET /sessions/:id` · `GET /sessions/:id/slots` · `GET /sessions/:id/reviews` · `GET /tutors/:id` (all public, for guest browsing) |
| tutor | `GET /tutor/summary` (cashable, incoming, next payout) · `GET/POST /tutor/sessions` · `PATCH /tutor/sessions/:id` · `POST /tutor/sessions/:id/slots` (online or face to face; overlap check; seats by level and call size) · `GET /tutor/limits` (seats you may open now, online and face to face, and what the next level unlocks) · `GET /tutor/slots?when=upcoming\|past` · `PATCH /tutor/slots/:id` · `POST /tutor/slots/:id/cancel` · `PATCH /tutor/profile` · `GET /tutor/slots/:id/bookings` · `POST /tutor/bookings/:id/decline` |
| bookings | `GET /bookings/quote?slotId=&voucherItemId=` (checkout sheet: price, voucher, balance after, problem) · `POST /bookings` · `GET /bookings?when=upcoming\|past` · `GET /bookings/:id` · `POST /bookings/:id/cancel` · `GET /vouchers` (unused) · `POST /bookings/:id/review` · `POST /reviews/:id/helpful` |
| cart | `GET /cart` (items flagged when they can't be booked) · `POST /cart/items` · `PATCH/DELETE /cart/items/:id` · `POST /cart/checkout` (all-or-nothing; failures listed per item) |
| wallet | `GET /wallet` (balance, top-up packs and limits, top-ups still waiting) · `GET /wallet/transactions` · `POST /wallet/topups` · `GET /wallet/topups/:ref` (re-checks PayMongo if still awaiting) |
| cash-outs | `GET/PUT /cashouts/account` (PUT needs the password) · `POST /cashouts` · `GET /cashouts` |
| chat | `GET /conversations` · `POST /conversations` (direct or support) · `GET/POST /conversations/:id/messages` · `POST /conversations/:id/read` · `POST /messages/:id/session-request` (accept/decline) |
| notifications | `GET /notifications` · `POST /notifications/:id/read` · `POST /notifications/read-all` |
| gamification | `GET /missions` (today's and this week's, with level progress, points and the day streak) · `POST /missions/:id/claim` · `GET /points/history` · `GET /shop` · `POST /shop/:id/buy` · `GET /inventory` · `POST /inventory/:id/equip` · `POST /inventory/unequip` · `GET /leaderboard?board=hive\|hall&role=learner\|tutor&college=&sort=points\|sessions\|rating` |
| live | `POST /slots/:id/live/start` (tutor; from 15 min before the start; returns the tutor's call token for online slots) · `POST /slots/:id/live/token` (tutor, or learner with a confirmed booking, only while live, online slots only) · `POST /slots/:id/live/end` (tutor; completes and pays) |
| files | `GET /files/avatars/:name` and `/files/shop/:name` (signed-in users, both listeners) · `GET /files/ids/:name` and `/files/receipts/:name` (admin listener only) · `GET /cashouts/:id/receipt` (the tutor's own receipt) |
| admin (tailnet-only listener; 60 routes, built in Phase 7) | `GET /admin/dashboard` · `GET /admin/analytics?from&to` · `GET /admin/reports/:kind?format=csv\|pdf&from&to` (summary, topups, cashouts, bookings, honey-ledger, users) · `GET /admin/audit-logs` |
| admin: sign-ups | `GET /admin/registrations` · `GET /admin/registrations/:id` · `POST /admin/registrations/:id/approve` · `/reject` · `/link` · `POST /admin/registrations/bulk-approve` (strong matches ≥ 85) · `GET /admin/registrations/batches` · `POST /admin/registrations/batches/:id/undo` · `GET/POST /admin/roster` · `PATCH /admin/roster/:id` · `POST /admin/roster/import?dryRun&deactivateMissing` (CSV) · `GET /admin/roster/template` · `GET /admin/tutor-applications` · `POST /admin/tutor-applications/:userId/approve` · `/reject` |
| admin: users and money | `GET /admin/users` · `GET/PATCH /admin/users/:id` · `POST /admin/users/:id/status` · `/reset-password` · `/honey-adjust` · `GET /admin/users/:id/transactions` · `GET /admin/topups` · `GET /admin/topups/:ref` · `POST /admin/topups/:ref/recheck` · `GET /admin/cashouts?status&when=due\|overdue` · `GET /admin/cashouts/summary` · `GET /admin/cashouts/:id` · `POST /admin/cashouts/:id/mark-paid` (multipart: `gcashReference` + `receipt` image) · `/reject` · `GET /admin/ledger-audit` (Honey and points) · `GET /admin/sessions/live` · `POST /admin/sessions/live/:id/end` (Phase 6) |
| admin: catalog and support | `/admin/catalog/categories`, `/featured`, `/shop-items` (+ `/:id/image`), `/missions`: GET, POST, PATCH `/:id` (featured also DELETE) · `GET /admin/support/conversations` · `GET /admin/support/conversations/:id` · `GET/POST .../:id/messages` · `POST .../:id/read` · `GET/POST /admin/announcements` · `POST /admin/announcements/preview` (recipient count) |
| outside `/api/v1` | `POST /webhooks/paymongo` · `GET /pay/return` · `GET /health` |

Every private route has auth + role middleware; a test walks the route table and fails if one doesn't.
Every list query is scoped to its owner (fixes the v1 "read any chat" bug). Errors use one shape:
`{ "error": { "code", "message", "details" } }`.

### Realtime (Socket.IO, token checked on connect)
Rooms: `user:<id>` (every device), `conv:<id>`, `slot:<id>`, `admins`.
Events: `message:new` · `message:read` · `message:updated` (session request answered) · `typing` · `presence` ·
`notification:new` · `notifications:unread` · `points:updated` · `level:up` · `wallet:updated` ·
`topup:updated` · `cashout:updated` · `booking:new` (tutor) · `booking:updated` · `slot:updated` (room change) ·
`slot:cancelled` · `slot:reminder` · `slot:live` and `slot:ended` (booked learners, the tutor, admins) · `cashout:new` (admins) ·
`support:new` (admins) · `tutor_application:updated` (the applicant).
Admins only (Phase 7): `registration:new` · `registrations:changed` (approved, rejected, linked, batch approved or undone, roster
re-match) · `tutor_application:new` · `cashout:updated` · `support:updated` (answered) · `support:read`.
Messages are saved first, then emitted; the client sends a `clientId` so retries never duplicate.

### Jobs (single API instance; Asia/Manila)
| Job | When | Does |
| --- | --- | --- |
| Top-up reconcile / expiry | every minute | ask PayMongo about top-ups waiting > 2 min; expire after 30 min; keep asking about expired or failed ones every 15 min for 4 h 15 min (GCash checkouts stay open 4 h) |
| Session reminders | every minute | notify booked learners and tutor 15 min before start |
| Slot auto-close | every 5 min | Q2 / Q3 rules |
| Sunday cash-out summary | Sun 07:00 | notify admins: count and pesos due today, overdue ones (built in Phase 7; once per Sunday even after a restart) |
| Ledger audit | daily 03:00 | flag wallet ≠ ledger drift |
| ~~Token cleanup~~ | — | not needed: a TTL index on `refreshTokens.expiresAt` removes expired tokens (Phase 1) |

Mission periods and the monthly leaderboard use date keys, so they need no reset job.

---

## 9. Screens

**SkillHive app** (phone: bottom bar; Windows ≥ 840 px: side rail with Honey balance, two-pane chat and sessions):
login (with sign-up status check, guest browse) · 3-step sign-up (+ ID photo, referral) · home (honeycomb
categories, featured tutors, mission bee) · category · search · session page (real slots, seats left) ·
checkout sheet · booking confirmed · HiveCart · my bookings (upcoming/past, join, cancel, review) · Honey wallet
(packs, custom amount, history) · top-up pending/return · HiveChat list + thread (typing, receipts, online dot,
session-request cards) · add friend · notifications · leaderboard (Hive / Hall of Fame, pinned own rank) ·
profile + missions · shop · inventory (equip) · apply as tutor · tutor home "Your hive" · create session
(details → slots) · slot bookings · cash-out + history · live call (learner and tutor views, screen share,
raise hand, chat) · settings (dark mode, password, log out).

**Admin app** (Windows): login · dashboard · registrations · enrolled students · tutor applications · users ·
sessions (live rooms) · top-ups · cash-outs · reports · analytics · notifications · catalog · support inbox.
Cash-out alerts arrive as a Windows toast, an in-app pop-up and a red count.

---

## 10. Build phases

Each phase ends with the exit check passing; commit at the end of each phase.

| Phase | Work | Exit check |
| --- | --- | --- |
| **0. Set-up** | `.gitignore` (env, uploads, `.local`, build); backend scaffold (TS strict, Express 5, ESLint, vitest); `flutter create` app at root (android, ios, windows) and `admin_app/` (windows); `packages/skillhive_core` with tokens + fonts; copy v1 assets; v1 dump to `backend/.local/`; `.env.example`; accept Android licences | `npm test` green; both apps open a placeholder window with `flutter run -d windows` |
| **1. Backend foundation** | config validation, DB + transaction helper, error handler, rate limits, pino logging; auth (bcrypt, 15-min access, rotating 30-day refresh with reuse detection); users + public field projection; registrations with roster match (port v1 `compare_registrations` weights; ≥ 85 requires a student-ID match); uploads (type/size checks, random names); audit log; Socket.IO auth; `create-admin` script | tests: login/refresh/reuse/revoke; register → status check; no password hash in any response; route-table auth test |
| **2. Catalog and tutor tools** | categories, featured (manual + auto), sessions, slots with real dates and overlap check, search, tutor profile | tests: overlap rejected; search finds by title, skill, tutor |
| **3. Honey wallet** | wallet service + ledger; PayMongo client; top-ups; webhook with signature check; reconcile + expiry jobs; `/pay/return`; cash-out account, requests, Manila payout-date logic; admin adjust; ledger audit | tests: duplicate webhook credits once; bad signature rejected; late webhook → reconcile credits; ₱20 → 19 Honey; cash-out below 100 rejected; payout date for every weekday; reject returns Honey. Manual: a real PayMongo test-mode GCash top-up end to end through a Tailscale Funnel URL |
| **4. Bookings and HiveCart** | book (rule 5), vouchers, cart checkout, learner cancel (≥ 24 h), tutor decline / cancel slot, completion + escrow release, auto-close job, reminders | tests: 10 parallel bookings for 3 seats → exactly 3 succeed, balances right; voucher can't be used twice; refunds restore Honey, voucher and seat; completion pays full price |
| **5. Social and gamification** | conversations, messages, read receipts, typing, presence, support conversations; notifications; missions from server events; claim; points ledger; shop purchase (points + level in one step); equip; XP and levels; leaderboard; reviews (completed bookings only) with averages | tests: non-participant can't read a chat; buying with too few points or too low a level fails cleanly; mission claim is one-time; second review on a booking rejected |
| **6. Live sessions** | LiveKit tokens with per-role grants, go live / end, room per online slot (room `maxParticipants` = `VIDEO_CALL_MAX_PEOPLE`); face-to-face slots use the same start / end buttons with no room, so Q2 and Q3 apply to them too, admin participant list and force end | tests: learner without booking gets 403; token only while live; end releases escrow |
| **7. Admin API** | admin listener (port 4001) with its own Socket.IO; dashboard counts, registrations bulk approve + undo, roster CSV import, users, top-ups, cash-outs (mark paid with receipt), reports (CSV, PDF), analytics, announcements, catalog CRUD, support | tests: admin routes don't exist on the public listener (404); non-admin gets 403 on every admin route; undo batch; mark-paid stores reference and notifies the tutor |
| **8. Data** | demo seed (categories, tutors, sessions, slots, shop items, missions, roster, admin); MySQL importer: parse the dump, map the three v1 IDs to one ObjectId, hash plaintext passwords, set "must reset password", convert "Monday 09:00-10:00" slots to dated slots, dry-run report | importer runs on the real v1 dump with a count report per table and no errors |
| **9. Admin app** | sidebar shell, login, the 13 pages, live toasts, CSV/PDF export, Windows build | `flutter build windows` succeeds; a full Sunday walk-through: tutor requests → admin toast → mark paid → tutor notified |
| **10. SkillHive app** | design system widgets, auth + secure storage, every screen in §9, wallet + GCash deep link, socket client, LiveKit call screen, responsive desktop layouts | Android APK + Windows build run against the deployed test API; a learner tops up, books, chats, joins a live call; a tutor goes live, ends, cashes out |
| **11. Deploy and handover** | server PC scripts in `backend/deploy/windows/` (MongoDB service + replica set + auth, API service via NSSM, Funnel on 443 and Serve on 8443, nightly backup task); production `.env`; import v1 data; `paymongo-webhook-setup` against the Funnel URL; LiveKit Cloud keys; Windows installers for both apps (MSIX or Inno Setup) pointed at the right URLs; signed Android APK; setup guide in `docs/` | the server PC is set up from the guide alone; a restore from last night's backup works; the full test-mode flow passes from a phone on mobile data |
| **Later** | Firebase Cloud Messaging for alerts while the app is closed (Q1); iOS build and screen share (Q8) | — |

Phases 1–8 are the proposal's steps 1–2 (backend and data); 9, 10 and 11 are its steps 3, 4 and 5.
Phases 9 and 10 can overlap once Phase 7's API is stable.

**Progress** (branch `skillhive-2.0-build`)

| Phase | Status |
| --- | --- |
| 0. Set-up | Done Dec 4, 2026: backend check green (13 tests, incl. transactions on a real replica set); both apps analyze clean, tests pass, build and launch on Windows. Android licences still to accept. |
| 1. Backend foundation | Done Dec 4, 2026: backend check green (85 tests in 11 files, one shared in-memory replica set). All four exit checks have tests. Also run for real: both listeners, sign-up, pending login, `create-admin` → forced password change, sockets refused without a token, no secrets in the server log. Details below. |
| 2. Catalog and tutor tools | Done Dec 4, 2026: backend check green (132 tests in 14 files, incl. seats per slot by level, and online vs face-to-face slots). Exit checks covered: overlap rejected (within a request, against existing slots, across sessions, and under 5 simultaneous requests); search finds by title, part of a word, skill and tutor, and needs every word to match. Details below. |
| 3. Honey wallet | Code done Dec 4, 2026: backend check green (175 tests in 17 files). Every automated exit check has a test: a duplicate webhook credits once (also 8 deliveries at once); bad, missing, tampered and wrong-mode signatures get 401; a late webhook is covered by the reconcile job (and a payment after expiry still lands); ₱20 → 19 Honey; cash-out below 100 refused; payout date for every weekday around Manila midnight; reject returns the Honey. Also run for real: server + jobs, signed webhook, duplicate, tampered → 401, return page, no secrets in the log. **Still to do: the manual PayMongo test-mode top-up through a Funnel URL** (needs your test keys; steps in §12). Details below. |
| 4. Bookings and HiveCart | Done Dec 4, 2026: backend check green (191 tests in 18 files). Exit checks covered: 10 learners booking 3 seats at once → exactly 3 bookings, winners charged and the rest untouched; a voucher can't be used twice (one after another, on two phones at once, or twice in one cart); refunds give back the Honey, the voucher and the seat (learner cancel, tutor decline, tutor cancels the slot, and the Q2 job); completion pays the tutor the full price even when a voucher covered all of it. Also: cart checkout is all or nothing, even when a voucher is spent elsewhere mid-checkout; the ledger audit is clean afterwards. Details below. |
| 5. Social and gamification | Done Dec 4, 2026: backend check green (244 tests in 21 files). Exit checks covered: someone outside a chat gets 404 on reading, sending, marking read and answering a session request, and nothing changes; buying with too few points (402) or too low a level (403) changes nothing (points, inventory and ledger checked); a mission reward pays once, also when 6 claims arrive at once (the next day's daily missions are new rewards); a second review of a booking gets 409, also when 5 arrive at once. Also: one border bought once from 5 simultaneous taps; parallel buys can't overspend; the points audit is clean afterwards. Details below. |
| 6. Live sessions | Code done Dec 5, 2026: backend check green (261 tests in 22 files). Exit checks covered: a learner without a booking gets 403 (never booked, declined, another tutor; live or not); a token is given only while the slot is live (409 before and after, and for face-to-face classes); ending releases the held Honey to the tutor and closes the room (also by the Q3 job and an admin). Also: tokens are really signed and checked with LiveKit's verifier (tutors can share their screen, learners can't, the room limit travels in the token); a LiveKit outage leaves the slot scheduled; admin end with refunds leaves the ledger audit clean. `npm run livekit:check` passed Dec 5, 2026 against the real LiveKit Cloud project (room created, token signed and verified, room listed and deleted); the real call is tried with the app in Phase 10. Details below. |
| 7. Admin API | Done Dec 5, 2026: backend check green (311 tests in 29 files). Exit checks covered: every admin route (60, plus the ID-photo and receipt files) answers 404 on the public listener, with or without a student's token; every private admin-listener route gives 403 to a signed-in non-admin; undoing the last batch deletes its accounts and puts the sign-ups back in the queue, and is refused for an older batch, once an account has been used, or when referral points were already spent; mark-paid stores the GCash reference and receipt, takes the held Honey, and notifies the tutor (a second mark-paid is refused). Also: roster CSV import with dry run and per-line errors, reports as CSV (Excel-safe, formulas neutralised) and PDF, the Sunday summary sent once. Details below. |
| 8. Data | Done Dec 5, 2026: backend check green (331 tests in 32 files). Exit check covered: the importer runs on the real v1 dump (`backend/.local/skillhivedb-v1.sql`, 12 merge-conflict blocks) with a row per v1 table and no errors: 7 accounts, 13 roster students, 2 sign-ups, 4 categories, 6 sessions, 8 dated slots, 4 featured, 21 shop items, 9 inventory items, 6 chats with 61 messages; 6 bcrypt hashes kept and 3 plain-text passwords hashed; both ledger audits clean afterwards (a test runs it whenever the dump is present). Demo seed: `npm run seed:demo` builds a working hive through the real services, past classes included, ledgers clean (tested). Details below. |
| 9. Admin app | Done Dec 5, 2026: `flutter analyze` clean in `admin_app` and `skillhive_core`; 4 admin widget tests and 15 core tests pass; backend check still green (331 tests in 32 files). Exit checks: `flutter build windows` succeeds (`admin_app/build/windows/x64/runner/Release/skillhive_admin.exe`); the Sunday walk-through passes end to end on Windows against a real server (`admin_app/integration_test/sunday_walkthrough_test.dart`): Jorge asks for 100 Honey on Saturday → the admin app pops it up and raises a Windows toast → the server clock moves to Sunday 09:00 → the admin marks it paid with a GCash reference → Jorge has a `cashout.paid` notification and his cash-out shows paid with that reference. Widget tests also cover sign-in (wrong password, a student account refused), the red counts, and mark-paid sending the reference and receipt as one multipart form. Details below. |
| 10. SkillHive app | Code done Dec 7, 2026: `flutter analyze` clean (app, admin app, core); 7 app widget tests, 4 admin and 15 core tests pass; backend check still green (331 tests in 32 files). Exit checks: `flutter build windows` succeeds (`build/windows/x64/runner/Release/skillhive.exe`), and both end-to-end flows pass on Windows against a real server with real LiveKit calls (`integration_test/`). Learner: Ana tops up ₱200 through the test GCash checkout and sees the Honey arrive, finds Liza’s new session by search, books it, messages Liza from My Bookings and gets her reply live, then joins the call when Liza goes live, raises her hand and leaves. Tutor: Jorge goes live from "Your hive" with Miguel booked, ends the session (the booking completes and its Honey becomes cashable) and cashes out all of it to GCash. `flutter build apk --debug` succeeds (`build/app/outputs/flutter-apk/app-debug.apk`), **but the app hasn’t run on Android yet**: the emulator doesn’t start on this PC (see §12). The flows ran against `npm run dev:memory` on this PC; the deployed test API comes in Phase 11. The tests caught four app bugs, now fixed: two bottom bars took the whole phone screen; the top-up screen never saw the Honey arrive (it expected `paid`; the server says `honey_added`); every Honey update rebuilt the pages and re-opened an ended call; and the cash-out amount could be stale right after a call. Details below. |
| Feed, follows, reactions and session pictures (2.1) | Planned Dec 8, 2026 in `docs/FEED_PLAN.md`, decisions confirmed the same day; being built before Phase 11. |
| Shared prices, max learners and available times (2.2) | Planned Dec 9, 2026 in `docs/SHARED_PRICE_PLAN.md`; waiting for decisions G1–G10. |

Phase 1 notes, for later phases:

- **Both listeners already run** (public 4000, admin 4001). Login, refresh, logout, change password, `/me` and avatars are on both. Sign-up and user lookup are public-listener only. ID photos (`/files/ids`) are admin-listener only. Phase 7 adds the admin routes.
- **Accounts with only the admin role can't sign in on the public listener.** Their password is never checked there, so the internet-facing API can't be used to guess admin passwords. A student who is also an admin can use both apps.
- **Registration review** (`approveInSession`, `approveRegistration`, `rejectRegistration`) is built and tested as service functions; Phase 7 puts routes on them. Bulk approval runs `approveInSession` for several sign-ups in one transaction.
- ~~Approval gives the learner role only.~~ Changed in Phase 2: an approved Forager Bee sign-up is a tutor at once (see the Phase 2 notes).
- **Refresh tokens work exactly once.** Two refreshes with the same token, even at the same moment, end that login (theft detection). The Phase 10 API client must run one refresh at a time and queue other requests behind it.
- **Roster score is a faithful v1 port:** one typo in the name gives name similarity 76, not ~95. Strong matches still need the student ID (no-ID cap 50).
- **Uploads:** every image is decoded and re-encoded to WebP under a random name, which strips EXIF (GPS). Max 5 MB; JPEG, PNG and WebP accepted. Files are served only through access-checked routes.
- **Socket.IO:** a token is checked on connect; each socket joins `user:<id>`, plus `admins` on the admin listener. `deps.realtime` sends events and drops a user's sockets on password change.

Phase 2 notes, for later phases:

- **Forager Bee sign-ups are tutors on approval** (roles learner + tutor), as in v1 and the proposal's sign-up step 2; the admin sees the choice while reviewing. Existing learners use `POST /me/apply-tutor`. Approve and reject are service functions; Phase 7 adds the admin routes. `beeType` is derived from the tutor role.
- **Browsing is public** (guest browse). A session shows only while it is active, its category is active and its tutor is an active tutor. Each list shows a session's next slot that still has a seat. Avatars still need sign-in, so guests see initials.
- **Overlap:** a tutor's open slots (scheduled or live) never overlap, across all their sessions; slots that only touch end to start are fine. Every slot change bumps `tutorProfile.scheduleVersion` inside the transaction, so simultaneous requests conflict and are retried. Tested: 5 simultaneous requests → exactly 1 slot. With the lock removed, all 5 got through.
- **Slot rules:** start in the future and at most 90 days ahead; 15 min to 4 h long; times rounded to the minute. A booked slot can't be moved, and its capacity can't drop below the seats taken. Both rules are repeated in the update filter, so Phase 4 bookings can't race them.
- **Seats per slot grow with the tutor's level** (Q13), **and an online slot also fits one video call** (Q14): online = the smaller of the level's seats and `VIDEO_CALL_MAX_PEOPLE − 1`; face to face = the level's seats. The level is read inside the same transaction that takes the schedule lock. A batch with one slot over the limit saves nothing. The error names the slot and says which limit was hit: `seats_above_level_limit` (with what the next level unlocks) or `seats_above_video_call_limit` (with how many a face-to-face class could take). If a tutor's limit drops (settings changed), their existing slots keep their seats and may be lowered, but not raised past the new limit. Levels come from XP in Phase 5; until then everyone is level 1 (2 seats) unless the v1 import (Phase 8) brings a level over.
- **Online or face to face is set per slot** (default online), so one session can have both. A face-to-face slot needs a venue; an online slot never has one. The class type can change only while nobody has booked (like the time). The venue can still change after booking (a room swap); since Phase 5 the booked learners are notified when it does.
- **Still to come:** ~~`/tutor/summary` needs the wallet (Phase 3).~~ Built in Phase 3. ~~Cancelling a booked slot (with refunds), `/tutor/slots/:id/bookings` and `/tutor/bookings/:id/decline` need bookings (Phase 4).~~ Built in Phase 4. ~~`/sessions/:id/reviews` needs reviews (Phase 5).~~ Built in Phase 5. ~~An admin edit to a tutor's name must call `refreshTutorSearchText` (Phase 7).~~ Done in Phase 7.

Phase 3 notes, for later phases:

- **One door for Honey:** only `modules/wallet/wallet.service.ts` changes balances (`credit`, `debit`, `holdForCashout`, `releaseHold`), each inside the caller's transaction, each writing a ledger line with a unique idempotency key. It writes the new wallet only if the wallet is still what it read. Emit `wallet:updated` after the transaction commits. Phase 4 uses `debit` for bookings (type `booking_payment`), `credit` for refunds (`booking_refund`) and `credit(..., { cashable: true })` for tutor earnings (`earning`).
- **Spending uses Honey that wasn't earned first** (Q4): cashable becomes min(cashable, new balance). Tested.
- **Top-ups are credited in one function** (`creditPaidTopup`) used by the webhook, the reconcile job and `GET /wallet/topups/:ref`. A top-up moves to `honey_added` once; the ledger key is `topup:<reference>`. A payment for the wrong amount, currency or mode is never credited (logged as an error for a person to check). A payment that lands after `expired` or `failed` still counts: GCash checkouts stay open for 4 hours.
- **Webhook:** `POST /webhooks/paymongo` (public listener only) reads the raw body; the signature is HMAC-SHA256 of `<t>.<raw body>` with the webhook secret, compared with `te` in test mode and `li` in live mode. PayMongo's current docs page for this didn't load while building, so the manual test is also the check that this is still the format. Events are deduplicated by ID; an event for the other mode (test vs live) is ignored.
- **Limits:** at most 3 top-ups waiting for GCash per user; packs ₱100, ₱200, ₱500, ₱1,000 or any ₱20 step from ₱20 to ₱5,000. Without PayMongo keys, top-ups answer 503 and the wallet says `available: false`.
- **Cash-outs:** tutors only, at least 100 Honey, from earned Honey only. The request copies the GCash account, so a later change can't redirect it. Changing the account needs the password and is audited (last 4 digits only). Payout date: Mon–Sat → that Sunday; Saturday after the cut-off or any Sunday → the next Sunday (Asia/Manila). Mark paid and reject are service functions; Phase 7 adds the admin routes, the receipt upload and the "overdue" view.
- **Admin adjust and ledger audit** are service functions (Phase 7 adds routes). The audit runs daily at 03:00 Manila and logs any wallet that differs from the sum of its ledger lines. ~~Phase 8: imported v1 balances must be written as `opening_balance` ledger lines, or the audit flags them.~~ Not needed: v1 had no Honey wallet, so imported accounts start at 0 Honey.
- **`/tutor/summary`** shows the wallet, the next payout, pending cash-outs and `incomingHoney` (the full price of the tutor's held bookings, since Phase 4).
- **Jobs** run in the API process (`src/jobs/scheduler.ts`): top-up reconcile every minute, ledger audit daily. Tests call the job functions directly.

Phase 4 notes, for later phases:

- **Booking is one transaction** (`bookInSession`): take the seat (only while `bookedCount < capacity`, the slot is scheduled and hasn't started) → own-slot, still-listed and already-booked checks → voucher owned → used → booking → `debit`. Any failure undoes all of it. "Still listed" uses the catalog's rule: session active, category active, tutor an active tutor. Tested: 10 learners at once for 3 seats → exactly 3 bookings and 3 debits; one voucher on two phones at once → one booking.
- **A booking keeps its money:** `priceHoney` (the session price when booked), `discountHoney` and `paidHoney`, held (`escrow: held`) until the session ends. A refund returns `paidHoney`, the voucher (Q5) and the seat. Completion pays the tutor the full `priceHoney` as cashable Honey; SkillHive funds the voucher discount (rule 6).
- **Ending a booking early:** the learner cancels up to `CANCEL_WINDOW_HOURS` (24) before the start; the tutor declines one learner with a reason before the start; the tutor cancels the whole slot and everyone is refunded (`POST /tutor/slots/:id/cancel` now answers `{ slot, refunded }`). Every refund emits `booking:updated` and `wallet:updated` to the learner.
- **`completeSlot(deps, { slotId, tutorId? })` is Phase 6's End button:** live → completed, every held booking released to the tutor, `tutorProfile.sessionsDone` and the session's `completedCount` +1. ~~Nothing sets a slot `live` yet (Phase 6 does), so until then only Q2 runs on real slots.~~ Since Phase 6, `POST /slots/:id/live/start` sets it live and `/live/end` calls this.
- **Jobs:** `slot-auto-close` every 5 min (Q2: a scheduled slot past its end is cancelled with refunds, `cancelledBy: system`; Q3: a live slot `AUTO_COMPLETE_AFTER_HOURS` past its end is completed and paid); `slot-reminders` every minute, once per slot (`reminderSentAt`), to the tutor and every booked learner. ~~Reminders and refunds are socket events only for now.~~ Since Phase 5 they are also stored as notifications.
- **HiveCart** is one document per user, at most 20 items, the same on every device. Seats are taken only at checkout. `GET /cart` flags any item that can't be booked (`slot_full`, `slot_started`, `slot_unavailable`, `already_booked`, `voucher_unavailable`, `voucher_repeated`) and leaves it out of `payableTotalHoney`. Checkout pays for the chosen `itemIds` (all by default) in one transaction: flagged items → 409 `checkout_blocked` listing them; a problem found mid-checkout → 409 `checkout_failed` naming the item; nothing is charged either way. `expectedTotalHoney` (cart) and `expectedPaidHoney` (single booking) refuse a payment whose amount changed since it was shown.
- **Vouchers** are `inventoryItems` with `kind: 'voucher'` and a copy of their terms (`percentOff` or `honeyOff`, capped at the price). Phase 5's shop creates them; the tests insert them directly. `GET /vouchers` lists unused ones; the quote shows the discount each would give.
- ~~**Phase 6:** a learner's live token needs `Booking.exists({ slot, learner, status: 'confirmed' })`.~~ Built in Phase 6.

Phase 5 notes, for later phases:

- **Chat is private to its participants.** Every conversation route looks the chat up with the caller in `participants`, so anyone else gets 404 (not 403), whether reading, sending, marking read or answering a session request. Tested for each route. There is one direct chat per pair (unique `key`), and staff-only accounts can't be messaged.
- **Messages are saved, then pushed** (`message:new` to every participant). A resend with the same `clientId` returns the saved message (200, not 201), so a flaky connection never doubles a message. Reusing a `clientId` in another chat is refused (`client_id_reused`). Unread counts live on the conversation and are cleared by `POST /conversations/:id/read`, which also sends `message:read`.
- **Typing and presence** go over the socket only. The app sends `typing { conversationId }` and the other participant gets `typing { conversationId, userId }`; it is dropped for chats the sender isn't in. `presence { userId, online }` goes to everyone with a direct chat with that user when their first device connects or their last one disconnects. Online state is kept in memory in the API process (one instance), on the app listener only.
- **Session requests** are chat messages sent to a tutor (`not_a_tutor` otherwise). Only the receiver answers, once (`request_answered`), and both see `message:updated`. Accepting doesn't book anything; the learner still books a slot.
- **Support chats** (`type: support`) have one participant, the student; their unread count for staff is under the `support` key, and each message sends `support:new` to the `admins` room. **Phase 7** adds the admin routes to list support chats and answer them (`fromSupport: true`).
- **Notifications** are written by `notify()` after a transaction commits; it never throws, so a failed notification can't undo a booking or a payment. Each push (`notification:new`) carries the new unread count; reading one or all sends `notifications:unread` to the user's other devices. Types so far: `booking.new`, `booking.refunded`, `slot.reminder`, `slot.venue_changed`, `session.completed`, `review.request`, `review.new`, `topup.credited`, `topup.failed`, `cashout.paid`, `cashout.rejected`, `mission.completed`, `level.up`, `referral.joined`.
- **One door for points:** `changePoints` (`modules/gamification/points.service.ts`) runs inside the caller's transaction, can't take points below 0 (402 `not_enough_points` with how many are missing), and writes a `pointsLedger` line with a unique key (`mission:<progressId>`, `shop:<inventoryId>`, `referral:<userId>`). `pointsEarned` only grows, so spending never lowers a Hall of Fame rank. `auditPoints()` lists any user whose points differ from their ledger; **Phase 7** gives it a route next to the Honey audit. ~~**Phase 8:** imported v1 points must be written as `opening_balance` lines.~~ Done in Phase 8.
- **XP and levels:** `LEVEL_XP` lists the total XP for each level (default 0, 150, 300, 600, 1000, 1500, 2100, 2800, 3600, 4500, so "Level 3, 340 / 600 XP" as in the proposal). XP comes from claimed missions and completed sessions (`XP_PER_SESSION_LEARNED` 20, `XP_PER_SESSION_TAUGHT` 30). A level never goes down: the level shown is the higher of the stored level and the level from XP. **Phase 8:** a v1 account keeps its level even with little XP. A level-up sends `level:up` and a notification naming the shop items it unlocked and, for tutors, the bigger slots.
- **Missions are counted on the server** by `track(deps, user, event)` after an action commits: `login` (app login and refresh), `booking_made` (once per booking, so a 3-item checkout counts 3), `session_attended`, `session_taught`, `message_sent`, `review_posted`, `leaderboard_viewed`, `friend_referred`. Days and weeks (from Monday) follow the Manila clock and are part of the progress key, so nothing has to be reset. A claim moves `claimedAt` from empty to now in the same transaction that pays the points and XP, so it pays once even when sent many times at once (tested). The nine default missions are added at start-up if missing and never overwritten; **Phase 7** lets admins edit them. `weekly-teach-2` is shown to tutors only.
- **Shop:** buying checks the item is still on sale, the price the app showed (`expectedPricePoints`), the level (403 `level_too_low`) and the points, then adds the item, all in one transaction; nothing changes if any check fails. A border or badge is owned once (`ownedKey` unique; 5 taps at once → one purchase), vouchers can be bought again and go straight to `GET /vouchers`. Equipping copies the item's name and image onto the user, so every public view shows it without another lookup. **Phase 7** adds shop item images (upload and `GET /files/shop/:name`) and the admin catalog.
- **Leaderboard:** Hive = this month (points earned, or completed sessions); Hall of Fame = all time. Students are users without the tutor role; Tutors can also be ranked by rating (more reviews first on a tie). Nobody with 0 is listed. Ties share a rank (1, 2, 2, 4). `me` is always returned (rank `null` when you have nothing yet, `inBoard: false` when you're looking at the other role's board). It's worked out in memory from every candidate, which is fine for one university; past a few tens of thousands of users it should move to a cached aggregation.
- **Reviews:** only the learner of a completed booking, once (409 `already_reviewed`, also for simultaneous submits). The session's and the tutor's average change in the same transaction, with an update pipeline (Mongoose 9 needs `updatePipeline: true` for that). "Helpful" is a toggle, never on your own review. `GET /sessions/:id/reviews` is public, newest or most helpful first. Bookings now carry `review` and `canReview`.
- **Completing a session** also adds `sessionsAttended` and XP to each learner and XP to the tutor, and asks each learner for a review.
- **Referrals:** the referrer is told when their friend's sign-up is approved, and it counts for "Refer a friend". With `REFERRAL_REWARD_POINTS` above 0 they also get points (key `referral:<newUserId>`). **Phase 7:** bulk approval must call `afterApproval` after its transaction, and undoing a batch must decide what happens to referral points already paid (suggestion: take them back with a negative `referral` line, or don't allow undo once paid). Done in Phase 7: taken back, and undo is refused if they were already spent (see the Phase 7 notes).

Phase 6 notes, for later phases:

- **LiveKit is behind one adapter** (`modules/live/video.ts`): `VideoService` signs join tokens on this server and talks to LiveKit's room API through `VideoRooms`, which tests replace with an in-memory fake. Tokens are really signed in tests and checked with LiveKit's own verifier. Without the three `LIVEKIT_*` settings `deps.video` is null: online slots answer 503 `video_unavailable` on Go live, face-to-face classes still work. Setting only some of the three, or a URL that isn't `wss://`, stops the server at start-up. `npm run livekit:check` tries the real settings.
- **Go live** (`POST /slots/:id/live/start`, the slot's tutor): from 15 minutes before the start until the end (`too_early` with `opensAt`, `slot_over`). For an online slot the room `slot-<slotId>` is created first, with `maxParticipants` = `VIDEO_CALL_MAX_PEOPLE`, so a LiveKit outage leaves the slot scheduled (503) instead of live without a call. A second tap returns the same call. Booked learners get `slot:live` and a `slot.live` notification; admins get `slot:live`. Once live, nobody new can book (bookings need a scheduled slot that hasn't started).
- **Join tokens** (`POST /slots/:id/live/token`): the tutor, or a learner whose booking is confirmed. Anyone else gets 403 `not_booked` whatever the slot's state (tested for never booked, declined, another tutor); then 409 `slot_not_live` unless live, and 409 `no_video_call` for a face-to-face class. Identity = user ID, so a second device replaces the first; name = full name; attribute `role`. Tutors may publish camera, microphone and screen share; learners camera and microphone only. Both may send data messages and set their own attributes (chat, raised hand, Q7's "Unmute?" prompt). No one gets `roomAdmin`. Tokens last 15 minutes; once connected LiveKit keeps the connection going itself, so the app only asks for a new token to reconnect after a long drop. The room limits travel in the token too (`roomConfig`), so a room LiveKit closed while empty comes back with the same limit.
- **End** (`POST /slots/:id/live/end`): `completeSlot`, which now also closes the room (best effort; LiveKit closes empty rooms anyway) and sends `slot:ended` to the tutor and admins as well as the learners. The Q3 job closes the room the same way.
- **Admin Live rooms** (admin listener): `GET /admin/sessions/live` lists live slots with tutor, session, booked count, `overtime`, and who is on each call (role tutor, learner or unknown; `participantsError` if LiveKit couldn't be asked). `POST /admin/sessions/live/:id/end` with `{ outcome: complete | refund, reason }`: complete counts the session and pays the tutor; refund cancels it, refunds every learner (`cancelledBy: 'admin'`) and pays nothing. Both are audited (`live.ended_by_admin`) in the same transaction and tell the tutor (`slot.ended_by_admin`).
- **Not built (not needed yet):** LiveKit webhooks (who actually joined), server-side mute or removal of a learner by the tutor, and recording. If attendance ever has to decide payment, add the `participant_joined` webhook (the SDK has `WebhookReceiver`) before changing the money rules.
- **Phase 10:** the call screen connects with `call.url` + `call.token`; reads `role` from participant attributes; if the token request answers `slot_not_live`, it waits for the `slot:live` event before asking again. Screen sharing on Android needs the foreground-service setup (risk table).

Phase 7 notes, for later phases:

- **Admin routes exist only on the admin listener** (`modules/admin/admin.routes.ts` registers them all), each with role `admin`. The public listener answers 404 for every one of them (tested by sending each), so the internet-facing API doesn't even reveal they exist. Every action that changes something writes an `auditLogs` line with the admin, the IP and the details; `GET /admin/audit-logs` reads them (filter by exact action or a prefix ending in `.`, e.g. `cashout.`).
- **Sign-up review:** the queue filters by status, search and minimum score; the detail shows roster matches, the linked roster entry, conflicts (username or student ID already taken) and the referrer. Approving one uses the linked roster entry, else the top match if it's strong. **Bulk approve** takes the chosen sign-ups (or every pending one) whose match is strong (≥ 85) and approves them in one transaction as a batch; the rest come back with a reason (`not_strong`, `username_taken`, ...). Referrers are told and paid after the commit (`afterApproval`).
- **Undo batch** (decided here, Phase 5 left it open): only the newest batch that isn't undone, and only while none of its accounts has been used (login, refresh token, Honey, points, a chat, or a friend signed up with their code); 409 `batch_in_use` lists who. Referral points paid for the batch are taken back with a negative ledger line (`referral-undo:<id>`); if a referrer has already spent them, 409 `referral_points_spent` and nothing changes. Undo deletes the accounts, their notifications and mission progress, and puts the sign-ups back to pending.
- **Roster import** (`POST /admin/roster/import`, CSV, ≤ 5 MB, ≤ 20,000 rows): columns found by name (aliases such as "Student No." or "Name"); `dryRun=true` reports what would change without saving; `deactivateMissing=true` deactivates students not in the file. Errors are listed by line and good lines still import (unless dry run). After any roster change, pending sign-ups are re-scored.
- **Users:** profile corrections (name, student ID, email, college, course, year; `null` clears) are audited before and after, and a tutor's name change refreshes session search. Deactivating signs the user out everywhere at once (token version, refresh tokens, sockets). An admin can't change their own status, and the last active admin can't be deactivated. **Password reset** gives a 16-character one-time password once (`Cache-Control: no-store`, never logged or audited) and forces a new password at login; admin accounts are refused (403): reset them on the server with `npm run create-admin -- --username <name> --reset`. Honey corrections go through `adjustHoney` and tell the user (`wallet.adjusted`).
- **Cash-outs:** a request notifies admins (`cashout.requested`) and sends `cashout:new`. The list defaults to status requested, with `when=due` (payout date today or earlier) and `when=overdue` (before today). Mark paid needs the GCash reference; the receipt image is optional, saved as WebP and removed again if the payment can't be marked. Admins see receipts at `/files/receipts/:name` (admin listener); the tutor sees their own through `GET /cashouts/:id/receipt` on the app listener. The Sunday job (07:00 Manila) notifies admins once per day with what is due and overdue.
- **Top-ups:** list and detail with totals; `recheck` asks PayMongo again and credits through `creditPaidTopup` if paid (503 without PayMongo keys, 409 if no checkout was ever made, 502 if PayMongo fails).
- **Ledger audit route** returns the Honey audit and the points audit together, with `clean: true` when both are empty.
- **Reports:** CSV starts with a BOM and uses CRLF so Excel opens "Peña" correctly; any text starting with `= + - @` gets a leading `'` (CSV injection). PDF: A4 landscape, header repeated per page, "Page n of m"; ₱ is written "PHP" because the built-in PDF fonts lack the sign. Limits: 20,000 rows for CSV, 2,000 for PDF (`X-Report-Truncated: true` when cut). Ranges are Manila dates, at most 366 days, default the last 30. Every export is audited.
- **Analytics:** one entry per day of the range (zeros included, for charts), totals, top tutors, categories and sessions. Dashboard: what needs attention (pending sign-ups and strong matches, tutor applications, cash-outs due and overdue, unread support), users, today and live sessions.
- **Catalog:** categories (slug from the name, unique), featured tutors with optional start and end dates (only tutors; one pick per tutor per category), shop items (a voucher needs exactly one of `percentOff` or `honeyOff`; the kind can't change; art uploaded at `/:id/image`, 512 px WebP), missions (title, target, rewards, audience, order and active can change; key, event and period can't, because progress is keyed on them).
- **Support:** the inbox lists support chats with the student, last message and unread count. Admins answer as "SkillHive Support" (`fromSupport: true`, same `clientId` retry rule as chat); answering clears the inbox count and notifies the student (`support.reply`). Every admin sees the same inbox.
- **Announcements** go to all, learners (no tutor role) or tutors, optionally one college (case ignored), active non-staff accounts only, as `announcement` notifications in chunks of 500. Preview gives the count first.
- **Tutor applications:** approve and reject now notify the student (`tutor_application.approved` / `.rejected` with the note).
- **Notification types added:** `cashout.requested`, `cashout.summary` (admins), `wallet.adjusted`, `support.reply`, `announcement`, `tutor_application.approved`, `tutor_application.rejected`.
- **Phase 9:** live toasts come from the admin socket events above plus `notification:new` (admins receive `cashout.requested` and `cashout.summary` as notifications). Uploads are multipart (`file` for the roster, `receipt` for mark-paid, `image` for shop art). Reports download as attachments; the file name is in `Content-Disposition`.

Phase 8 notes, for later phases:

- **Importer** (`npm run import:v1 -- --file .local/skillhivedb-v1.sql`): a dry run that prints a row per v1 table (rows, imported, skipped and why), what it would create, passwords, pictures and warnings, then says whether the target database is empty. `--apply` writes. It writes only into a database with no SkillHive data yet (admins made with `create-admin` are fine); anything else is refused, so it can't run twice or mix with real records. Everything goes in one transaction; pictures saved before a failure are removed again. An `import.v1` audit line records the counts.
- **The dump:** phpMyAdmin, read by `modules/import/sql-dump.ts` (strings, escapes, comments, several INSERTs per table). It has merge-conflict blocks; the newer side is kept (`--conflict-side first` keeps the other). `DATETIME` columns are Manila wall-clock time, `TIMESTAMP` columns are UTC.
- **One person, one ID:** v1 used `users.user_id`, `tutors.id` and student IDs; each imported account gets one ObjectId, and `legacy.v1UserId` keeps the old number. Usernames that aren't valid in 2.0 become `v1.user<id>`, duplicates `<name>.<id>`. A username or student ID already used by an existing admin is renamed (`<name>.v1`) or dropped, with a warning. v1 admin accounts are not imported: make 2.0 admins with `create-admin`.
- **Passwords:** bcrypt hashes are kept, plain-text ones are hashed, and every imported account must choose a new password at first login (`mustChangePassword`). **For the real import use `--reset-passwords`**: the v1 dump has been public, so no v1 password should keep working; each user then gets a one-time password from the admin app's Reset password.
- **Slots:** each weekly v1 time ("Monday 09:00-10:00") becomes dated online slots: the next one at least an hour away, plus one per extra week with `--weeks <1-12>`, within 90 days. Overlapping, too short or too long, unreadable or orphaned ones are skipped with a reason; capacity is capped at the tutor's seat limit. No bookings come across.
- **Points** become `opening_balance` ledger lines (key `opening_balance:v1:<id>`), so the points audit is clean; XP and level come with them (the level is never lower than v1's). v1 had no Honey wallet, so Honey starts at 0 for everyone. Borders and badges carry over with what was worn; unused, unexpired vouchers carry over; expired voucher items are imported switched off.
- **Chats:** direct chats between two imported people; a second chat for the same pair is merged into the first; deleted, empty, non-text and back-to-back duplicate messages are dropped; nothing shows as unread. Group chats are skipped.
- **Not carried over** (each listed in the report with the reason): bookings, notifications, feedback and ratings (the averages stay on sessions and tutors), sign-up review history, admin logs, verification requests, voucher usage, transactions, attendance, Firebase file links, rewards, tutor_categories.
- **Pictures:** `--assets <SkillHive 1 checkout>` brings avatars and shop art (saved as WebP like uploads); without it they're reported as not found and the apps show initials and plain items.
- **Demo seed** (`npm run seed:demo`, `modules/demo/seed.ts`): for development and demos only; refused with `NODE_ENV=production` and on a database with SkillHive data. Every account's password is `honeybee123`: admin `admin` (admin app), tutors `maria.santos` (level 7), `jorge.mirano` (5), `liza.moreno` (3) and `rico.tan` (1), learners `ana.lopez`, `miguel.bautista`, `jessa.cruz`, `daniel.gomez` (with a pending tutor application) and `karen.villanueva` (joined with Ana's code). It also makes 6 categories, a 15-student roster, 10 sessions, 5 past classes taught and reviewed on their own days (the services' clock is moved back for them), 11 upcoming slots with 8 bookings (Rico's accounting class is full), paid GCash top-ups, Maria's cash-out waiting for Sunday, shop items with art (some bought and worn), 3 chats (one to support, one with a session request), a HiveCart item, and 3 sign-ups to review (exact, rough and no roster match). Records' `createdAt` is the real time, so analytics show the seed on the day it ran.
- **Phase 11:** on the server, dry-run the importer against the production database first, then `--apply --reset-passwords --assets <v1 checkout>`.

Phase 9 notes, for later phases:

- **Running it:** `cd admin_app; flutter run -d windows` talks to `http://127.0.0.1:4001`, the admin listener on this PC. For another server pass `--dart-define=API_URL=https://<pc>.<tailnet>.ts.net:4011`, the port the server's `tailscale serve` gives the admin listener (§10's "On the server"); `tool/build-installer.ps1 -Admin` builds the installer with it. The session is kept in Windows' credential store (flutter_secure_storage, key `skillhive_admin_session`). A non-admin account is refused at sign-in; an account that must change its password sees only that page until it has.
- **Shell:** a sidebar with the 13 pages and red counts (sign-ups, tutor applications, cash-outs due, unread support) from `/admin/dashboard`, re-read every minute and after each live event; a top bar with Live / Reconnecting, the notification bell and Log out. The minimum window is 1100 × 700 (scaled for the screen's DPI), set in `windows/runner/win32_window.cpp` (`WM_GETMINMAXINFO`).
- **Live events:** `cashout:new` and `support:new` show a pop-up in the app and a Windows toast (local_notifier; clicking the toast opens the page); `registration:new` and `tutor_application:new` show a pop-up; the other admin events refresh the lists they affect. Pop-ups close by themselves after 10 s, or 20 s for money.
- **Pages:** Registrations (filters; approve the ticked rows or every strong match, with the skipped ones and why; batches with undo; the detail shows the ID photo, roster matches with Link, conflicts and the referrer). Enrolled students (add and edit; CSV import is checked first and then applied, with a "full roster for a new term" switch; template download). Users (correct details; deactivate or reactivate with a reason; reset password shows the temporary password once with Copy; Honey correction; Honey history). Cash-outs (Due, Open, Paid, Rejected, All; Mark paid is enabled from the payout date and sends the reference and the optional receipt in one request; reject with a reason; the receipt opens full size). Reports (6 kinds as CSV or PDF for a date range, saved through the Save dialog, with a notice when `X-Report-Truncated` is set; the audit trail with a filter). Analytics (presets and a custom range, totals, three daily charts with hover tooltips and a table view; series colours are the validated blue and orange). Notifications (inbox with mark read; announcements show the recipient count before sending). Catalog (categories, featured tutors with a tutor picker, shop items with picture upload, missions). Support inbox (two panes; Enter sends; each reply carries its own `clientId`; opening a thread marks it read).
- **GCash numbers** are stored as 11 digits; the apps show them as "0900 000 0587" (`HiveFormat.gcash`), and Copy puts the digits alone on the clipboard.
- **Deviation:** data_table_2 is not used; `HiveTable` in `admin_app/lib/widgets/common.dart` (header row, tappable rows, pager) covers every list.
- **skillhive_core** now holds the API client (`HiveApi`: one token renewal for many waiting requests, renewal shortly before expiry, multipart retried after a renewal, downloads with their file name), `HiveSocket`, `HiveFormat`, the JSON helpers, `PageOf`, `PublicUser`, `NotificationItem`, `ChatMessage` and `AuthImage` (pictures behind the bearer token). Phase 10 builds on the same.
- **A throwaway server for app work:** `npm run dev:memory` (`backend/scripts/dev-memory.ts`) starts an in-memory replica set, runs the demo seed and serves both listeners. It never reads `.env`, so it can't touch a real database or real keys. `--saturday`, `--sunday` or `--now <ISO>` shift the server's clock; `--control-port 4199` lets a local test move it (`POST /clock` with `{"advanceMinutes": n}` or `{"now": "..."}`). `backend/src/runtime.ts` (`startApi`) is the start-up that `server.ts` and dev-memory share.
- **The walk-through test:** `npm run dev:memory -- --saturday --port 4100 --admin-port 4101 --control-port 4199` in `backend`, then `flutter test integration_test -d windows --dart-define=API_URL=http://127.0.0.1:4101` in `admin_app`. Restart the server before running it again: Jorge's Honey is spent and the clock has moved on.

Phase 10 notes, for later phases:

- **Running it:** `flutter run -d windows` in the repository root talks to `http://127.0.0.1:4000`; on Android it talks to `http://10.0.2.2:4000` (this PC as the emulator sees it). Pass `--dart-define=API_URL=<url>` for another server (Phase 11 builds with the Funnel URL). The session is kept in secure storage (key `skillhive_session`), and dark mode is a setting on the device. Debug Android builds allow plain `http://` (`android/app/src/debug/AndroidManifest.xml`); release builds need HTTPS.
- **The throwaway server for app work:** `npm run dev:memory -- --fake-gcash --livekit`.
  - `--fake-gcash` adds a test GCash checkout (`backend/scripts/dev-gcash.ts`, on `--gcash-port`, default 4002): a page with Authorize and Fail. It uses no PayMongo account and no money.
  - `--livekit` makes real video calls through the LiveKit project in `backend/.env`. Only the `LIVEKIT_*` and `VIDEO_CALL_MAX_PEOPLE` lines are read.
  - `--host-name 10.0.2.2` makes the checkout and return links reachable from the Android emulator.
- **Layout:**
  - Phones get a bottom bar: Home, Bookings, HiveChat, Leaderboard, Profile.
  - Windows 840 px or wider get a side rail with the Honey balance and Top up (with labels from 1200 px), and HiveChat shows the list and the thread side by side.
  - A tutor's Home is "Your hive": money, the next slot with Go live / End, coming up, and their sessions. A Learn / Your hive switch lets them browse as a learner.
  - The Windows window can't be made smaller than 400 × 640 (`windows/runner/win32_window.cpp`).
- **Guests** see Home, search, categories, and session and tutor pages. Anything personal (booking, chat, wallet, the other tabs) asks them to log in.
- **Live updates:**
  - One Socket.IO connection while signed in (`lib/app/live_events.dart`) keeps these current: the balance, points, level, the bell and chat badges, and the lists.
  - Notifications and level-ups also show a snack bar for a few seconds.
  - Chat threads (typing, Seen, new messages) and the call screen listen to the same stream.
- **Top-ups:**
  - The app starts the top-up and opens PayMongo's GCash checkout in the browser or the GCash app.
  - It then shows "Waiting for GCash". That screen asks `GET /wallet/topups/:ref` every 4 seconds (the server re-checks PayMongo) and also reacts to `topup:updated`.
  - On Android, the return page's `skillhive://wallet?topup=<ref>` link brings the app back to that screen.
  - A finished top-up's status is `honey_added`.
- **Live call:**
  - Calls use LiveKit behind our own screen.
  - Everyone joins with the camera off. Learners also join with the microphone off; the tutor's microphone starts on.
  - Raise hand, the call chat, and the tutor's Unmute / Mute for a learner go over LiveKit data messages (topics `hand`, `chat`, `control`). A control message is obeyed only when it comes from the tutor.
  - The tutor can share a screen or a window from Windows.
  - End closes the call for everyone (`slot:ended`) and pays the tutor.
- **Deviations:**
  - Material rounded icons are used instead of Lucide. They come with Flutter and match the admin app.
  - Windows doesn't register the `skillhive://` link, because that needs the installer's registry entries. The waiting screen's re-check covers it until Phase 11's installer adds them.
  - Screen sharing from Android isn't offered: it needs a foreground service. It's left for later, with iOS (Q8).
  - The exit check ran against `npm run dev:memory` on this PC, not a deployed test API; that comes in Phase 11. The same tests run there with `--dart-define=API_URL=...`, except the top-up step: on a real server it goes through PayMongo's test checkout by hand.
- **Builds:**
  - `flutter build windows` makes `build/windows/x64/runner/Release/skillhive.exe`. If it fails with "Cannot open source file … cpp_client_wrapper", builds have alternated between `C:\` and `c:\` spellings of the project path (a PowerShell window and VS Code, say): Flutter compares build paths case-sensitively and each build deletes the files the other just unpacked. Delete `build/.last_build_id` and build again. `tool/build-installer.ps1` does both for you.
  - `flutter build apk --debug` makes `build/app/outputs/flutter-apk/app-debug.apk`. The first build took about 27 minutes (Gradle and the WebRTC plugin); later ones are much faster. A release APK needs an HTTPS API address, so Phase 11 builds it signed and pointed at the Funnel URL.
  - **Not run on Android yet.** Both emulators on this PC (Pixel 6, Small Phone) use the Android 37 image with 16 KB pages, and it hangs at start here (WHPX is available). The learner end-to-end test should run unchanged on Android: start the server with `--host-name 10.0.2.2` and pass `-d <device> --dart-define=API_URL=http://10.0.2.2:4100`. The tutor test checks the Windows-only screen-share button.
- **Things to keep in mind:**
  - **`Center` inside `bottomNavigationBar`:** give it `heightFactor: 1`. Without it, the bar takes the whole screen and the page body never lays out.
  - **Riverpod 3 pauses providers that only hidden screens watch.** A screen under the call screen reloads only when it shows again, and until then shows the old data. So money amounts come from the session's wallet, which live events and End keep current; the tutor summary is only the fallback.
  - **The router refreshes only when the sign-in status or the tutor role changes** (`routerProvider`). A refresh re-runs the redirect and rebuilds the pages; refreshing on every wallet update re-created the open call screen, which then tried to join again.
- **skillhive_core** gained `HiveApi.put` and `HiveSocket.emit` (for typing).
- **Tests:**
  - Seven widget tests run against a fake server (`test/support/fakes.dart`): sign-in, guest browsing, checkout, HiveCart, top-up, chat, and a tutor's cash-out.
  - The end-to-end tests are `integration_test/learner_flow_test.dart` and `integration_test/tutor_flow_test.dart`. To run them:
    1. In `backend`, start the server: `npm run dev:memory -- --fake-gcash --livekit --host-name 127.0.0.1 --port 4100 --admin-port 4101`.
    2. In the root, run `flutter test integration_test/<file> -d windows --dart-define=API_URL=http://127.0.0.1:4100`, one file per run. With two files in one run, the second app sometimes failed to start.
    3. Restart the server before running them again: the tutors' test slots would overlap.

App updates (added Dec 7, 2026, after Phase 10; the app is now `2.0.0+1`), for Phase 11:

- **How it works:**
  - The app asks `GET /updates/latest?platform=windows|android` (public, no sign-in) when it opens and every hour after (`lib/app/updates.dart`).
  - A newer build shows a card in the corner of the app's pages (`lib/widgets/update_card.dart`) and in Settings > About. Later folds the card away for that version; Settings still offers it.
  - Install now downloads `GET /updates/:id/file` and checks it against the SHA-256 the server published. A file that doesn't match is deleted, not installed.
  - On Windows the app runs the installer (`installer/skillhive.iss`) silently with `/relaunch=1` and closes; SkillHive opens again on the new version. The install is per-user, so updating needs no administrator.
  - On Android it hands the APK to the phone's installer, which asks the person to confirm (`MainActivity.kt`, a FileProvider, `REQUEST_INSTALL_PACKAGES`). The first time, Android also asks them to allow SkillHive to install apps.
  - iOS never checks. Neither app shows the server's address anywhere (Settings and the admin app's sign-in page no longer do).
- **Publishing a build:**
  1. Raise `version:` in `pubspec.yaml` (for Android, don't let the `+N` go down) and add its section to `CHANGELOG.md`.
  2. Run `.\tool\build-installer.ps1 -Publish` for Windows, or `.\tool\build-installer.ps1 -Apk -Publish` for Android.
  3. The script signs in as an admin and refuses a version that isn't newer before it builds. It builds with `--dart-define=API_URL=...`, checks the build carries that address, then uploads to `POST /admin/updates` (admin API, admins only, multipart).
  4. It reads the addresses from `-ApiUrl` and `-AdminUrl`, or from the `SKILLHIVE_API_URL` and `SKILLHIVE_ADMIN_URL` environment variables. They are never written in the repository, and the script never prints them.
  5. Without `-Publish` it only makes `dist/SkillHive-Setup-<version>.exe` or `dist/SkillHive-<version>.apk`, for a first install by hand.
- **On the server:**
  - It keeps the two newest builds of each platform in `RELEASES_DIR` (default `./releases`, git-ignored), with their records in `app_releases`.
  - Publishing and the admin app need the admin listener reachable over the tailnet, and only there: `tailscale serve --bg --https=4011 http://127.0.0.1:4011` (Serve, never Funnel). 443 and 8443 are Funnel, so they're public, and 10000 belongs to another system on that PC.
- **The admin app's installer:** `.\tool\build-installer.ps1 -Admin` builds `admin_app` with `-AdminUrl` (or `SKILLHIVE_ADMIN_URL`) as its `API_URL` and makes `dist/SkillHive-Admin-Setup-<version>.exe` (`admin_app/installer/skillhive_admin.iss`). It has its own AppId, so it installs beside SkillHive, per user. The admin app has no updater: install a newer one over it by hand. It works only on a PC on the tailnet.
- **Android signing:** release APKs are still signed with this PC's debug key. A phone installs an update only when it is signed with the same key as the installed app. Set up a release key before the first real install, or every APK has to be built on this PC.
- **Tests:** `test/app_update_test.dart` (versions, reading a release, the download check, the card, Settings, no address on screen) and `backend/test/updates.test.ts`.

---

## 11. Testing approach

- **Unit:** rate math, payout dates (every weekday, around midnight Manila), roster match score, level thresholds.
- **Integration:** supertest against a real `mongod` replica set started by `mongodb-memory-server`
  (transactions included), one fresh database per test file.
- **Concurrency:** parallel requests for the last seat, a double webhook, double cash-out, double mission claim.
- **Security:** route-table auth test, owner-scoping tests per module, no secrets or hashes in any response.
- **Flutter:** widget tests against a fake server (admin: sign-in, red counts, live pop-ups, mark paid; SkillHive app: sign-in, guest, checkout, HiveCart, top-up, chat, cash-out); integration tests on Windows against `npm run dev:memory` (admin: the Sunday walk-through; SkillHive app: the learner and tutor flows with the test GCash checkout and real LiveKit calls); `flutter analyze` clean; manual
  end-to-end checklist in PayMongo test mode before each release.

---

## 12. What you set up (needed by the phase shown)

| Item | Needed by |
| --- | --- |
| Regenerate the exposed PayMongo key; make the v1 repo private | now |
| `flutter doctor --android-licenses` | Phase 0 |
| MongoDB Community Server on this PC, for development (tests need nothing installed). Port 27017 here belongs to another system's MongoDB 4.4: run SkillHive's own `mongod` as a replica set on another port (e.g. 27018) and point `MONGODB_URI` in `backend/.env` at it (it still says 27017). The seed and the importer refuse a server that isn't a replica set | Phase 1; before `seed:demo` |
| PayMongo test keys; payout account in the PayMongo dashboard | Phase 3 |
| **Phase 3 manual check:** put the test secret key in `backend/.env` (`PAYMONGO_SECRET_KEY=sk_test_…`) and set `PUBLIC_BASE_URL` to the Funnel address; start the API; `tailscale funnel 4000`; `npm run paymongo:webhook -- create https://<pc>.<tailnet>.ts.net/webhooks/paymongo` and put the printed `PAYMONGO_WEBHOOK_SECRET` in `.env`; restart; top up ₱20 from a signed-in account, open the checkout URL, press Authorize → the wallet shows 19 Honey within seconds (webhook), and a second try with Fail shows "failed" | Phase 3 |
| Tailscale on the machine that runs the API, with MagicDNS, HTTPS certificates and Funnel turned on in the tailnet's settings and policy | Phase 3 manual test |
| LiveKit Cloud project (URL, API key, secret): free account at cloud.livekit.io → create a project → Settings → Keys. Put `LIVEKIT_URL` (the `wss://…livekit.cloud` address), `LIVEKIT_API_KEY` and `LIVEKIT_API_SECRET` in `backend/.env`, then run `npm run livekit:check` (creates and deletes a test room; prints no secrets). Phase 10’s end-to-end tests make real calls through it with the app | Phase 6 (done Dec 5, 2026) |
| Tailscale on every admin PC, signed in to your tailnet | Phase 9 |
| An Android phone with USB debugging on, or an emulator that starts on this PC, to run the app on Android. The two emulators here use the Android 37 image with 16 KB pages, which hangs at start: in Android Studio’s Device Manager add a phone with a standard x86_64 image (API 35 or 36), which needs `flutter doctor --android-licenses` first | Phase 10 (still open) |
| Server PC: always on (sleep off), Node 24, MongoDB Community, Tailscale; a second drive or cloud folder for backups | Phase 11 |
| A new `JWT_ACCESS_SECRET` for the server's `.env` (don't reuse the development one), e.g. `node -e "console.log(require('crypto').randomBytes(48).toString('base64url'))"` | Phase 11 |
| The v1 dump and a SkillHive 1 checkout (for `--assets`) on the server, for the real import with `--reset-passwords` | Phase 11 |
| A Mac + Apple developer account, if iOS ships | later |

---

## 13. Risks

| Risk | Mitigation |
| --- | --- |
| PayMongo GCash details differ from the docs in practice (redirect, webhook payloads) | Build Phase 3 against test mode first; keep the reconcile job as a safety net |
| Money bugs from concurrent requests | All money paths in transactions with conditional updates; concurrency tests in CI |
| Screen sharing on Android needs a foreground-service setup; on iOS a broadcast extension | Windows and Android first; iOS screen share deferred (Q8) |
| `livekit_client` or other packages lag behind Flutter 3.47 | Pin versions in Phase 0 with a compile smoke test; vendor or swap a package that fails, as with Phosphor in 2.1 |
| Imported v1 data is inconsistent (three ID schemes, "7 booked of 3" slots) | Importer dry-run report; clamp or flag bad rows instead of failing |
| Server PC off, asleep or offline (power, ISP) → app and webhooks down | Sleep off, services start on boot, a UPS if possible; the reconcile job credits top-ups paid while the server was down |
| Disk failure on the server PC | Nightly database + uploads backups to a second drive or cloud folder, with a tested restore step in the setup guide |
| Funnel traffic is relayed by Tailscale with no guaranteed bandwidth | Fine for API and chat; video goes through LiveKit Cloud, not Funnel; images resized on upload |
| App closed → no alerts until FCM is added (Q1) | Missed notifications show in the app's list on next open |
