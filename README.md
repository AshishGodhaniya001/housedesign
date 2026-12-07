# RoyalNest Planner

RoyalNest Planner is a Flutter floor-planning app with an optional Node.js API
for authentication, cloud layout storage, and AI-generated house designs.

```bash
flutter pub get
flutter run
```

Without a backend, the planner still opens and local save/load continues to
work.

## Run the backend

```bash
cd backend
npm install
npm run start
```

The API listens on `http://localhost:8000` and creates
`backend/data/planner.db` automatically.

## Backend mail setup

Forgot-password OTP mail supports two modes:

- `MAIL_MODE=log`
  Local/dev mode. OTP prints in backend logs.
- `MAIL_MODE=smtp`
  Sends OTP to the user's inbox using SMTP credentials.

Create `backend/.env` from `backend/.env.example` and set your mail values.

## AI house design

The **AI Designer** mode ("AI Designer" card on the home screen) lets you
describe a house in natural language and get a ready-to-edit floor plan. The
backend sends your prompt to Google Gemini and returns a structured room
program that the app turns into a layout.

To enable it:

1. Get a free API key from <https://aistudio.google.com/apikey>.
2. In `backend/.env`, set `GEMINI_API_KEY=your-key-here`.
3. (Optional) pick a model with `GEMINI_MODEL` (default `gemini-flash-latest`;
   `gemini-2.5-flash` is a good stable choice).

Without a key the button still works and shows a clear "not configured" message.

## API configuration

The app resolves backend URLs in this order:

1. **In-app Server Settings** (set/edited inside the app, persisted)
2. `API_BASE_URL`
3. Platform defaults (`10.0.2.2` on Android emulator, `localhost` elsewhere)
4. Optional `API_LAN_BASE_URL`

### Real Android phone (important)

`10.0.2.2` only works on the **emulator**. On a real phone:

1. Start the backend on your PC (`cd backend` -> `npm run start`).
2. In the terminal, copy the printed **Phone** URL, for example
   `http://192.168.1.20:8000/api`.
3. On the phone app open **Sign In -> Fix connection** (or Profile -> Server
   settings).
4. Paste the URL **or just the IP** (`192.168.1.20`) and tap **Test -> Save**.
5. Sign in / Sign up again.

Phone and PC must be on the same Wi-Fi. If Test fails, allow inbound TCP
**8000** in Windows Firewall.

Build-time values are still supported:

```bash
flutter run --dart-define=API_BASE_URL=http://localhost:8000/api
flutter run --dart-define=API_LAN_BASE_URL=http://192.168.1.20:8000/api
```

## Main endpoints

- `GET /health`
- `POST /api/auth/register`
- `POST /api/auth/login`
- `POST /api/auth/forgot-password/send-otp`
- `POST /api/auth/forgot-password/verify-otp`
- `POST /api/auth/forgot-password/reset`
- `GET /api/auth/me`
- `POST /api/auth/logout`
- `GET /api/layouts`
- `GET /api/layouts/:id`
- `POST /api/layouts`
- `PUT /api/layouts/:id`
- `DELETE /api/layouts/:id`
- `GET /api/layouts/:id/versions`
- `POST /api/layouts/:id/restore/:version`
- `GET /api/projects`
- `POST /api/projects`
- `POST /api/ai/generate-plan` (body: `{ "prompt": "..." }`, needs `GEMINI_API_KEY`)
- `POST /api/ai/edit-plan` (body: `{ "prompt": "...", "currentProgram": {...} }`)

## PostgreSQL and backend operations

Create a PostgreSQL database with Neon or Supabase. Configure `DATABASE_URL` in Vercel with the provider's **pooled** connection URL for serverless traffic. Use a separate **direct** connection URL in a controlled migration job's `MIGRATION_DATABASE_URL`; migrations use session-level advisory locks. Set `DATABASE_SSL=verify-full`, distinct long random `CRON_SECRET` and `OTP_HASH_SECRET` values, SMTP credentials, and any AI provider keys in Vercel environment variables; do not commit `.env` files.

For local development, copy `backend/.env.example` to `backend/.env`, set `DATABASE_URL` and `DATABASE_SSL`, then run:

```bash
cd backend
npm ci
npm run migrate
npm start
```

Run `npm run migrate` against a target database before deploying app code, and use `npm run migrate:status` to inspect applied migrations. Migration files are numbered and forward-only. Use separate databases and credentials for development, staging, and production.

The daily Vercel cron calls `/api/cron/cleanup` with `Authorization: Bearer $CRON_SECRET`. Enable provider-managed backups and point-in-time recovery (PITR), and periodically verify a restore into a separate database. The SQLite file remains available for local legacy access and the one-time importer (`npm run migrate:sqlite`).

To import the old local planner database, back up `backend/data/planner.db`, run the PostgreSQL migrations, then stop the old backend and run `npm run migrate:sqlite -- "path/to/planner.db"` from `backend`. The import is idempotent. It copies users and owned layouts; users will need to sign in again because SQLite sessions are not transferred. PBKDF2 passwords are upgraded to bcrypt cost 12 after the user's next successful login. The importer reports layouts without a mapped owner or with malformed JSON as skipped.

For local database integration tests, start the disposable database with `docker compose up -d postgres` from `backend`, then set `TEST_DATABASE_URL=postgresql://postgres:postgres@localhost:55432/royalnest_test` and `DATABASE_SSL=disable` before `npm test`.

## Live deployment

Frontend (User Interface):
https://housedesign-77rnl8ezc-ashishs-projects-46c3bc24.vercel.app/

Backend API:
https://skill-deploy-xllj7w57xx-eub64sjfm-codex-agent-deploys.vercel.app/

To use the deployed API when running Flutter locally:

```bash
flutter run --dart-define=API_BASE_URL=https://skill-deploy-xllj7w57xx-eub64sjfm-codex-agent-deploys.vercel.app/api
```

## 3D preview

The project now uses the built-in Flutter mobile 3D preview screen for plan
visualization.
