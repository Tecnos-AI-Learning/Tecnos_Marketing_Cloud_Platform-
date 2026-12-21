# Quickstart: Tenant and User Management (001)

How to run the feature locally and prove it works end to end, including the SC-001 walkthrough.
Details live in [data-model.md](./data-model.md) and [contracts/openapi.yaml](./contracts/openapi.yaml).

## 1. Prerequisites

| Tool | Version | Notes |
|------|---------|-------|
| Node.js | 22 LTS | Pinned in `.nvmrc` / `engines`. (Node 26 is installed on the current dev machine; install 22 LTS alongside, e.g. with `fnm` or `nvm-windows`.) |
| pnpm | 9+ | `corepack enable` then `corepack prepare pnpm@latest --activate` |
| PostgreSQL | 16 | Official Windows installer; runs as a Windows service on `localhost:5432`. Note the superuser password you choose — it goes in your `.env` |
| Redis | 7.x | **Either** WSL2 + Ubuntu: `sudo apt install redis-server` (reachable from Windows at `localhost:6379`) **or** Memurai (Redis-compatible Windows service) |
| Mailpit | 1.x | Download the Windows binary and run `mailpit` (SMTP `1025`, web/API `8025`) |
| Gitleaks | 8.x | Required by the pre-commit hook (`git config core.hooksPath .githooks`) |

No Docker is needed on your machine (research R24).

## 2. Configure secrets (you, not Claude)

1. Copy `.env.example` to `.env` and fill in values yourself. Claude is blocked from reading or
   writing `.env`.
2. Variables this feature adds to `.env.example` (names only; see research R21):
   - Runtime: `DATABASE_URL`, `DATABASE_WORKER_URL`, `DATABASE_MIGRATION_URL`, `REDIS_URL`,
     `REDIS_KEY_PREFIX` (optional), `SMTP_HOST`, `SMTP_PORT`, `EMAIL_FROM`, `APP_ORIGIN`,
     `ENCRYPTION_KEY` (32 random bytes, base64), `PLATFORM_HMAC_KEY` (32 random bytes, base64),
     `PWNED_PASSWORDS_ENABLED`.
   - Local setup only: `DATABASE_ADMIN_URL` (your local PostgreSQL superuser), `APP_MIGRATOR_DB_PASSWORD`,
     `APP_API_DB_PASSWORD`, `APP_WORKER_DB_PASSWORD`.
   - Tests only: `TEST_DATABASE_ADMIN_URL` (a local role with `CREATEDB`; can equal
     `DATABASE_ADMIN_URL`), `TEST_REDIS_URL` (a dedicated logical DB, e.g. `redis://localhost:6379/15`),
     `MAILPIT_API_URL` (`http://localhost:8025`).
3. Generate random keys locally, e.g.
   `node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"`.

The API and worker refuse to start if any required variable is missing and print only the
missing variable **names**.

## 3. Start the stack

Make sure PostgreSQL (Windows service), Redis (WSL2 or Memurai) and `mailpit` are running, then:

```sh
pnpm install
pnpm services:check           # verifies PostgreSQL 16, Redis >= 7 and Mailpit are reachable
pnpm db:setup                 # once: creates roles and identity_dev / identity_e2e databases
pnpm db:migrate               # runs as app_migrator: tables, RLS, grants, functions
pnpm dev                      # api :3000, worker, web :5173 (proxy /api -> :3000)
```

If Redis runs in WSL2, start it with `wsl sudo service redis-server start` after each reboot
(or enable it with systemd in WSL).

- Web app: http://localhost:5173
- Mailpit inbox (all outgoing email): http://localhost:8025
- API docs (served from the contract): http://localhost:3000/api/docs

Local cookies use `Secure`; browsers treat `http://localhost` as a secure context, so this works
without TLS in development.

## 4. SC-001 walkthrough (target: under 5 minutes)

Start a timer.

1. **Sign up** — open http://localhost:5173/signup, enter company "Example Co", your name,
   `owner@example.test`, a 12+ character password. Expect "Check your email".
2. **Verify** — in Mailpit open the verification email, click the link. Expect to land in the
   Example Co workspace as Owner.
3. **Invite** — go to Users → Invite, enter `teammate@example.test`, role Marketer. Expect the
   invitation listed as Pending.
4. **Accept** — in Mailpit open the invitation email (it arrives within seconds; SC-004), click
   the link in a private window, enter a name and password. Expect to land in the same workspace
   as Marketer.
5. **Log in** — log out as the teammate, log back in with their email and password. Expect the
   workspace, and the Users menu hidden (Marketers cannot manage users).
6. **Check audit** — back in the Owner window, open Audit log. Expect `tenant.created`,
   `invitation.sent`, `invitation.accepted`, `auth.login` entries with your local time zone.

Stop the timer: the whole flow should take under 5 minutes.

## 5. Quick negative checks

| Check | How | Expected |
|-------|-----|----------|
| Enumeration (SC-007) | Request a password reset for a registered and an unregistered email | Same message both times; only the registered one receives mail |
| Lockout (FR-010) | 5 wrong passwords for the teammate within 15 min, then the right one | Locked message; correct password refused for 15 min |
| Deactivation (SC-005) | Owner deactivates the teammate while they are signed in | Teammate's next click → signed out; login refused |
| Isolation (SC-002) | Sign up a second company; as its Owner, call `GET /api/v1/users/{id of teammate}` | `404 not-found` |
| Permissions | As Marketer call `GET /api/v1/users` | `403 forbidden` |

## 6. Automated tests

```sh
pnpm test:unit            # Vitest: password policy, permission matrix, lockout, tokens
pnpm test:integration     # local PostgreSQL/Redis; throw-away identity_test_* DB per worker
pnpm test:isolation       # tenant-isolation suite (SC-002)
pnpm test:permissions     # one test per Permission Matrix cell (SC-003)
pnpm test:e2e             # Playwright; resets identity_e2e, uses Mailpit API, axe-core (WCAG AA)
pnpm lint && pnpm typecheck
```

Tests never touch `identity_dev`, Redis database 0 or other people's Mailpit messages: they use
`identity_test_*` databases (dropped afterwards), a dedicated Redis database with per-worker key
prefixes, and unique recipient addresses.

All of these run in GitHub Actions on every push, together with Gitleaks and `pnpm audit --prod`.

## 7. Reset local data

```sh
pnpm db:reset             # drops and recreates identity_dev, then migrates (local host only)
```

Mailpit messages can be deleted from its web UI; Redis dev keys with `redis-cli FLUSHDB` on
database 0 (dev only).
