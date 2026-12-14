# SkillHive 2.0

Learn from fellow students. Teach what you know.

SkillHive 2.0 rebuilds SkillHive on MongoDB, runs payments through an in-app currency (Honey) topped up
with GCash, pays tutors every Sunday, and replaces the PHP admin with a Windows app.
The build follows [docs/BUILD_PLAN.md](docs/BUILD_PLAN.md) phase by phase.

| Folder | What it is |
| --- | --- |
| `lib/`, `android/`, `ios/`, `windows/` | SkillHive app for learners and tutors (Flutter: Android, iOS, Windows) |
| `admin_app/` | SkillHive Admin (Flutter: Windows) |
| `packages/skillhive_core/` | Shared design system (colours, fonts, hexagon avatars); API client and models later |
| `backend/` | SkillHive API (Node 24, TypeScript, Express 5, MongoDB) |
| `docs/` | Build plan; setup guide later |

## Requirements

- Node 24 and npm
- Flutter 3.47 (Dart 3.13); Visual Studio with "Desktop development with C++" for Windows builds;
  the Android SDK with licences accepted (`flutter doctor --android-licenses`) for Android builds
- MongoDB 8 running as a replica set, for local development of the API (tests need nothing installed)

## Backend

```sh
cd backend
npm install
cp .env.example .env    # then fill in MONGODB_URI and JWT_ACCESS_SECRET
npm run dev             # public API on http://127.0.0.1:4000, admin API on :4001, health check at /health
npm run check           # typecheck + lint + tests
npm run create-admin -- --username hiveadmin --name "Hive Admin"   # prints a one-time password
npm run paymongo:webhook -- list                                     # PayMongo webhooks for the key in .env
npm run paymongo:webhook -- create https://<server>.<tailnet>.ts.net/webhooks/paymongo
```

The API runs two listeners: the public one (published with Tailscale Funnel) serves the SkillHive app; the
admin one (Tailscale Serve, tailnet-only) serves the admin app. Admin routes and admin sign-in exist only on
the admin listener. `npm run create-admin -- --username <name> --reset` gives an admin a new one-time password.

GCash top-ups need `PAYMONGO_SECRET_KEY` and `PAYMONGO_WEBHOOK_SECRET` in `.env` (test keys while developing);
without them the API runs and top-ups answer "not available". `paymongo:webhook create` registers the webhook and
prints its secret. A background job asks PayMongo about unsettled top-ups every minute, so local development works
even without a public URL for the webhook.

Tests start their own in-memory MongoDB replica set, so `npm test` works without a database.
Run them with `npm test`, not `npx vitest`: the npm script fixes a Windows drive-letter quirk.

## Apps

```sh
flutter run -d windows                 # SkillHive app (from the repo root)
cd admin_app && flutter run -d windows # SkillHive Admin
flutter test                           # in the root, admin_app/ or packages/skillhive_core/
```

## Never commit

`.env` files, `backend/uploads/`, and `backend/.local/` (the v1 SQL dump, which holds plaintext passwords).


npm run create-admin -- --username <name> --reset