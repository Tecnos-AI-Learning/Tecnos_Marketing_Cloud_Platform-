# Research: Tenant and User Management (001)

**Date**: 2026-12-21 | **Plan**: [plan.md](./plan.md) | **Spec**: [spec.md](./spec.md)

Each entry: Decision / Rationale / Alternatives considered. Numbers R1–R12 map to the twelve key
design decisions given for this plan; R13+ resolve the remaining technical unknowns.

---

## R0. Database access library: Drizzle ORM (not Prisma)

- **Decision**: Drizzle ORM with `drizzle-kit` generating plain SQL migrations, reviewed and
  committed. Row-Level Security policies, roles, grants, triggers and `SECURITY DEFINER` functions
  are written as hand-authored SQL migrations next to the generated ones.
- **Rationale**:
  - Tenant isolation (R1) needs every query to run inside a transaction that first executes
    `select set_config('app.tenant_id', $1, true)`. Drizzle exposes the transaction object
    directly (`db.transaction(async tx => …)`), so a single `withTenant(tenantId, fn)` helper can
    do this with no hidden connection switching.
  - Drizzle's queries map 1:1 to SQL, which makes RLS behaviour, `FOR UPDATE` row locking
    (ownership transfer, R10) and `FOR UPDATE SKIP LOCKED` (outbox relay, R7) explicit.
  - Migrations are plain SQL files: RLS policies, partial unique indexes and constraint triggers
    live in the same reviewed history as the tables.
  - No separate query-engine binary; faster test start-up and cold starts.
- **Alternatives considered**:
  - *Prisma*: excellent DX and migrations, but RLS requires wrapping every query in an interactive
    transaction via a client extension (`$extends` + `$transaction` + `set_config`), which is
    documented as a workaround, adds a round trip per query, and makes it easy for a raw query to
    escape the wrapper. Partial indexes and policies must be added as raw SQL anyway.
  - *Kysely*: also SQL-first, but no schema-to-migration generation; more manual work for the same
    result.

## R1. Tenant isolation: application context + PostgreSQL RLS (two layers, fail closed)

- **Decision**:
  - Every tenant-owned table has `tenant_id uuid not null` and RLS enabled **and forced**
    (`ALTER TABLE … FORCE ROW LEVEL SECURITY`), with one policy:
    `tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid` for `USING` and
    `WITH CHECK`. When the setting is absent the expression is NULL, so **no rows** are visible or
    writable — a missing filter fails closed.
  - The API connects as role `app_api` (`NOSUPERUSER NOBYPASSRLS`, not the table owner).
  - Application layer: a request-scoped `TenantContext` (Nest `AsyncLocalStorage`) is filled by the
    session guard. Repositories accept only a `TenantTx` produced by `withTenant(ctx, fn)`, which
    opens a transaction and runs `set_config('app.tenant_id', …, true)` (transaction-local, so a
    pooled connection never carries a stale tenant). Repositories also add explicit
    `where tenant_id = $ctx` filters (defence in depth and better query plans).
  - API paths never contain a tenant ID; the tenant always comes from the session. Records of other
    tenants are invisible under RLS, so lookups naturally return "not found" → HTTP 404, identical
    to non-existent IDs.
  - A lint rule (custom ESLint `no-restricted-imports`) forbids importing the raw `db` client
    outside `packages/db` and the auth lookup module (R3).
- **Rationale**: Constitution I requires isolation on every read/write; RLS makes a forgotten
  `WHERE` clause a test failure instead of a breach.
- **Alternatives considered**: application-only filtering (one bug = breach); schema-per-tenant or
  database-per-tenant (strong isolation but heavy migrations and connection counts for thousands of
  small tenants — revisit only for large enterprise tenants with a measured need, Principle VIII).

## R2. Sessions: opaque server-side sessions in Redis

- **Decision**:
  - On login, generate a 32-byte random session ID (`crypto.randomBytes`), send it as cookie
    `sid` with `HttpOnly; Secure; SameSite=Lax; Path=/`. In Redis store only
    `sess:{sha256(sid)}` → hash `{userId, tenantId, createdAt, lastSeenAt, csrfToken}`.
  - Idle timeout 30 min, absolute 12 h (spec FR-011; both values configurable). Each request
    refreshes `lastSeenAt` and sets the key TTL to `min(idle, absoluteDeadline − now)`.
  - A set `user-sessions:{userId}` lists the user's session hashes; "revoke all" (deactivation,
    reset, password change) deletes every key in the set in one `MULTI`. Revocation is effective on
    the next request.
  - Every authenticated request also reloads the user row (under RLS) to read current `role` and
    `status`, so role changes and deactivation take effect on the next action (FR-012, FR-018)
    even if a Redis delete were missed.
  - Session ID is rotated at login, sign-up verification and invitation acceptance (no fixation).
- **Rationale**: immediate revocation is a hard requirement; opaque IDs make that trivial.
  Hashing the ID in Redis means a Redis dump does not yield usable cookies.
- **Alternatives considered**: JWT access + refresh tokens (revocation needs a deny-list, i.e.
  server state anyway — explicitly rejected); sessions in PostgreSQL (works, but adds a write per
  request on the primary database; Redis is already required for BullMQ).

## R3. Pre-authentication lookups across tenants

- **Problem**: login, sign-up, password reset and link redemption must find a user or link by email
  or token **before** the tenant is known, which RLS forbids by design.
- **Decision**: a small set of `SECURITY DEFINER` SQL functions in schema `identity_auth`, owned by
  the migration role, with `search_path` pinned, each returning the minimum needed:
  - `find_login_candidate(email_normalized)` → user id, tenant id, password hash, status,
    verified flag, lock fields.
  - `email_in_use(email_normalized)` → boolean (users or live pending sign-ups).
  - `find_link(token_hash, purpose)` → link id, tenant id.
  The application immediately switches to `withTenant(tenantId)` and re-reads under RLS before
  acting. Only `apps/api/src/identity/auth-lookup/` may call these functions (lint rule).
- **Alternatives considered**: a BYPASSRLS role for the auth module (far broader than needed); a
  global "email → tenant" directory table (duplicates data that must stay consistent).

## R4. Passwords: Argon2id

- **Decision**: `@node-rs/argon2` (prebuilt binaries, no native build toolchain, works on Windows
  dev machines). Argon2id, memory 19 MiB, iterations 2, parallelism 1 (OWASP Password Storage
  Cheat Sheet minimum), parameters encoded in the hash so they can be raised later; rehash on
  login when parameters are outdated.
- **Policy** (FR-006): length ≥ 12 and ≤ 128 characters (upper bound avoids hashing abuse), no
  composition rules; reject if in the bundled common list or the breached-password check (R5).
- **Alternatives considered**: bcrypt (72-byte limit, weaker against GPUs); scrypt (fine, but
  Argon2id is the current recommendation); the `argon2` npm package (needs node-gyp on Windows).

## R5. Breached-password check (k-anonymity) with local fallback

- **Decision**: compute SHA-1 of the password, send only the first 5 hex characters to the
  Pwned Passwords range API with the `Add-Padding: true` header, and compare suffixes locally.
  Timeout 1.5 s. On timeout or error, **fail open to the local list only** and emit a metric
  `password_breach_check_unavailable_total`. A bundled list of the most common passwords
  (≈100k entries, loaded once into a `Set`) is always checked first.
- **Rationale**: the full password and full hash never leave the server; availability of sign-up
  does not depend on a third party (as specified).
- **Follow-up**: confirm the licence of the chosen common-password list before bundling it.
- **Alternatives considered**: local list only (misses breached-but-uncommon passwords); full
  offline breached-hash dataset (tens of GB; operationally heavy).

## R6. One-time links (verification, invitation, reset)

- **Decision**: token = 32 random bytes, base64url (256 bits). Store only `sha256(token)`; a fast
  hash is sufficient because the token is high-entropy. Single use: redemption runs
  `UPDATE … SET used_at = now() WHERE token_hash = $1 AND used_at IS NULL AND invalidated_at IS NULL AND expires_at > now() RETURNING …`
  so two concurrent clicks cannot both succeed. Issuing a new link for the same subject and purpose
  sets `invalidated_at` on earlier active links in the same transaction. Expiry: sign-up 24 h,
  invitation 7 days, reset 1 h. Tokens travel in the URL **fragment** of the email link
  (`/accept-invite#token=…`); the web app posts them in a request body, so they do not appear in
  server access logs, proxies or `Referer` headers.
- **Alternatives considered**: signed stateless tokens (cannot be made single-use or revoked
  without state); storing tokens in plain text (a database leak would allow account takeover).

## R7. Email sending: transactional outbox + BullMQ worker

- **Decision**:
  - Business transaction inserts a row in `outbox_messages` (kind, locale, encrypted payload) in
    the **same** transaction as the change, so an email is sent if and only if the change commits.
  - `apps/worker` runs a relay every 2 s: `SELECT … FOR UPDATE SKIP LOCKED LIMIT 100` on pending
    rows, enqueues a BullMQ job with `jobId = outbox id` (BullMQ de-duplicates), marks the row
    `queued`. The send job renders the template (i18next), calls `EmailProvider.send()` with the
    outbox ID as the idempotency key / `Message-ID`, then marks `sent`.
  - Retries: 8 attempts, exponential backoff from 10 s (≈ 40 min total), then `dead` + alert
    metric. A send that crashed after delivery but before marking may be retried; providers that
    support idempotency keys de-duplicate it, otherwise a rare duplicate *transactional* email is
    accepted (Principle V's "never twice" applies to marketing sends; noted for the campaigns
    feature).
  - `EmailProvider` interface with `SmtpEmailProvider` (Mailpit locally). **Production provider:
    decision pending** (out of scope for this plan).
- **Alternatives considered**: send inside the request (forbidden by Principle V); enqueue to
  BullMQ directly from the request (lost emails if Redis write fails after DB commit, or emails for
  rolled-back changes); PostgreSQL `LISTEN/NOTIFY` relay (lower latency but more moving parts; the
  2 s poll easily meets SC-004's 1-minute target).

## R8. Keeping tokens and personal data out of the outbox at rest

- **Decision**: the outbox payload (recipient address, names, one-time link URL) is encrypted with
  AES-256-GCM using `ENCRYPTION_KEY` from the environment, and the payload column is set to NULL
  once the message is `sent` or `dead`. The table keeps only kind, status, timestamps and attempt
  counts afterwards.
- **Rationale**: otherwise the outbox would hold plaintext one-time tokens, defeating R6.
- **Alternatives considered**: storing only IDs and re-creating the token at send time (tokens are
  hashed, so the plaintext cannot be re-derived).

## R9. Account enumeration resistance

- **Decision**:
  - Sign-up, resend-verification and password-reset always return `202 Accepted` with the same body.
    Sign-up for a registered email enqueues an "someone tried to sign up" notice instead of a
    verification email; the work done in both branches is the same shape (one outbox insert).
  - Login for an unknown email runs `argon2.verify` against a fixed dummy hash so timing matches a
    wrong password; response is the same `401` problem.
  - Lock message (spec Story 2, scenario 4) would reveal existence, so unknown emails get the
    same treatment: failures for unknown emails are counted in Redis under
    `login-fail:{hmac(email)}` and after 5 in 15 min they receive the same `423 account-locked`
    response.
  - Invitations to an email in another tenant return the generic "can't be invited" message (only
    authenticated Owners/Admins can see it, and it never names the tenant).
  - Integration tests assert identical status, body and headers; a timing test asserts the median
    difference between known/unknown email < 50 ms over 50 samples (SC-007).
- **Alternatives considered**: CAPTCHA on every form (hurts UX/accessibility; can be added later
  behind rate-limit triggers).

## R10. Lockout and rate limiting

- **Decision**:
  - Per account (FR-010): columns `failed_login_count`, `failed_login_window_started_at`,
    `locked_until` updated atomically in one SQL statement on each failure. On the 5th failure in a
    15-minute window, `locked_until = now() + 15 min` and an `account.locked` audit event is
    written. Successful login or password reset resets the counters (FR-027).
  - Per IP (abuse protection, also limits deliberate lockouts): `rate-limiter-flexible` with Redis.
    Login 30 / 15 min per IP; sign-up 10 / hour per IP; reset 10 / hour per IP and 3 / hour per
    email HMAC; resend-verification 5 / hour per email HMAC. Exceeding returns `429` with
    `Retry-After`.
- **Known trade-off**: per-account lockout lets an attacker lock a known user out for 15 minutes.
  Accepted for this version because the spec requires it; the per-IP limit narrows the attack.
  (This is the subject of the unanswered clarification on lockout policy.)
- **Alternatives considered**: progressive delays only; lock per account+IP. Deferred to the
  clarification outcome.

## R11. Audit log

- **Decision**:
  - `audit_events` (tenant-owned, RLS) written in the same transaction as the action. `app_api`
    has `SELECT, INSERT` only; a trigger also raises on `UPDATE`/`DELETE` unless the transaction-
    local flag `app.audit_purge = 'on'` is set, which only the retention function
    `identity_maint.purge_audit_events(interval)` sets (retention ≥ 1 year, run daily).
  - Failed logins for unknown emails go to `platform_security_events` (no tenant), storing
    `email_hmac` (HMAC-SHA-256 with `PLATFORM_HMAC_KEY`) instead of the address.
  - Never stored: passwords, hashes, tokens, session IDs. Stored: actor, action, target, IP,
    user agent (truncated to 256 chars), outcome, correlation ID, small `metadata` (e.g. old/new
    role, invited email).
  - Listing: keyset pagination on `(occurred_at desc, id desc)` with an opaque base64url cursor;
    filters: action (event type), actor, date range; page size 50 (max 200).
- **Alternatives considered**: writing audit events asynchronously (could lose events or record
  events for rolled-back actions); a separate audit database (not needed yet, Principle VIII).

## R12. Authorization: Permission Matrix as data

- **Decision**: `apps/api/src/identity/authz/permission-matrix.ts` declares each action from the
  spec's matrix with a rule `(actor, target?) => boolean` (e.g. `user.deactivate`: Owner → any
  non-Owner; Admin → only Marketer/Analyst; nobody → self). A Nest guard reads the `@Requires(action)`
  decorator on every controller method; a test fails the build if any route lacks the decorator
  or is not explicitly marked `@Public()`. Target-dependent rules are re-checked in the service
  after loading the target under RLS. `GET /auth/session` returns the actor's allowed actions so
  the web app can hide controls; the web app never enforces.
- **Alternatives considered**: CASL or another policy library (heavier than a 13-row matrix needs);
  role checks scattered in controllers (untestable against SC-003).

## R13. Exactly one Owner

- **Decision**: partial unique index `users_one_owner_per_tenant ON users(tenant_id) WHERE role = 'owner'`
  (at most one) plus a `DEFERRABLE INITIALLY DEFERRED` constraint trigger that checks, at commit,
  that each affected tenant has exactly one Owner (at least one). Check constraint: an Owner cannot
  be `deactivated`. Ownership transfer: one transaction, `SELECT … FOR UPDATE` both rows, verify
  target is an active Admin, demote Owner first then promote target (so the partial index is never
  violated mid-transaction), write audit event.

## R14. Email normalization

- **Decision**: `trim()` then lowercase (`toLowerCase()` in the app; the column is also checked by
  `CHECK (email_normalized = lower(btrim(email_normalized)))`). Unique index on
  `users(email_normalized)` platform-wide and on `pending_signups(email_normalized)`. The original
  form is kept in `email` for display. Unicode is NFC-normalized before lowercasing.

## R15. Time handling

- **Decision**: all timestamps `timestamptz`; the server and database run in UTC. User and tenant
  time zones are IANA names validated against `Intl.supportedValuesOf('timeZone')`. The web app
  formats with `Intl.DateTimeFormat` in the user's zone. The API returns ISO-8601 UTC strings.

## R16. API style and errors

- **Decision**: REST under `/api/v1`; OpenAPI 3.1 in `packages/contracts/openapi.yaml` (copied from
  [contracts/openapi.yaml](./contracts/openapi.yaml)), authored before code. TypeScript types
  generated with `openapi-typescript`; the web app uses `openapi-fetch` with those types. Errors use
  RFC 9457 `application/problem+json` with a stable `code` field (e.g. `invalid-credentials`,
  `account-locked`, `already-member`, `not-found`). Request validation with `zod` schemas derived
  from the contract; contract tests compare live responses with the OpenAPI document.
- **CSRF**: synchronizer token. `GET /auth/session` returns `csrfToken` (stored in the session);
  every non-GET authenticated request must send it in `X-CSRF-Token`; the server also rejects
  requests whose `Origin` is not the configured app origin. Pre-auth POSTs (login, sign-up) check
  `Origin` only.

## R17. Observability

- **Decision**: `pino` JSON logs via `nestjs-pino`; every log line carries `correlationId` (from
  `X-Request-Id` or generated), `tenantId`, `userId`, `jobId` in workers. A pino redaction list plus
  a serializer masks emails (`j***@e***.com`) and names; request bodies are never logged.
  OpenTelemetry SDK for traces (HTTP, pg, ioredis, BullMQ) and metrics: `auth_logins_total{result}`,
  `auth_lockouts_total`, `emails_sent_total{kind,result}`, `outbox_lag_seconds`,
  `password_breach_check_unavailable_total`. Exporter endpoint configured by environment; none in
  local dev except console.

## R18. Testing strategy

- **Decision**: Vitest everywhere. Unit tests for domain rules. Integration tests boot the Nest app
  against the locally installed PostgreSQL 16 and Redis 7 (see R24 for isolation of test data),
  applying real migrations (so RLS, triggers and indexes are tested). Dedicated suites:
  `tenant-isolation` (generated from a table of endpoint × record type) and `permissions` (one
  case per Permission Matrix cell). Playwright E2E against the local api/worker/web started on the
  `identity_e2e` database, reading emails through Mailpit's HTTP API; `@axe-core/playwright` on
  every screen with WCAG 2.1 AA rules. Tests are written first from acceptance scenarios
  (Principle IV).
- **CI**: GitHub Actions — gitleaks, lint, type-check, unit, integration, E2E; dependency audit
  (`pnpm audit --prod`, high severity fails). On GitHub's hosted runners PostgreSQL 16 and Redis 7
  run as Actions service containers and Mailpit as a downloaded binary; the same `db:setup` and
  test scripts are used as locally. This uses containers only on GitHub's infrastructure, not on
  developer machines.

## R19. Frontend

- **Decision**: React 19 + Vite + React Router + TanStack Query; `react-i18next` with all strings in
  `apps/web/src/locales/en/*.json` (Japanese added later without code change); Radix UI Primitives
  for accessible behaviour with the product's own styling (Principle IX: no copied design system
  look); forms with `react-hook-form` + `zod`. Session expiry → redirect to login with a notice.
  Email-link pages read the token from the URL fragment (R6).

## R20. Monorepo tooling

- **Decision**: pnpm workspaces with plain workspace scripts (`pnpm -r`); no Turborepo/Nx until
  build times justify it (Principle VIII). Shared TypeScript `tsconfig` and ESLint config in
  `packages/config`. Database schema, migrations and the tenant-transaction helper in
  `packages/db`, used by both `apps/api` and `apps/worker`.

## R21. Configuration and secrets

- **Decision**: all credentials come from environment variables, validated at start-up with `zod`
  (process exits with a list of missing *names*, never values). Locally they come from `.env`
  (git-ignored, blocked from Claude); deployed environments inject them from a secret manager
  (**provider pending**, with hosting). New variables are added to `.env.example` with empty
  values. Three database roles each get their own connection string: `DATABASE_URL` (app_api),
  `DATABASE_WORKER_URL` (app_worker), `DATABASE_MIGRATION_URL` (app_migrator).

## R22. Pending decisions (out of scope for this plan)

- Production email provider (behind `EmailProvider`).
- Cloud hosting and secret manager.
- Licence of the bundled common-password list.

## R24. Local services without Docker

- **Decision**: developers install the services natively; no Docker on developer machines.
  - **PostgreSQL 16**: official Windows installer, running as a Windows service on `localhost:5432`.
    `pnpm db:setup` (using `DATABASE_ADMIN_URL`, a local superuser) creates the roles
    `app_migrator`, `app_api`, `app_worker` and the databases `identity_dev` and `identity_e2e`.
  - **Redis 7**: either Redis 7 inside WSL2 (e.g. Ubuntu `apt install redis-server`; WSL2 forwards
    `localhost:6379` to Windows) or Memurai (a Redis-compatible Windows service). The app only needs
    `REDIS_URL`, so either works; `pnpm services:check` verifies the server reports version ≥ 7.
  - **Mailpit**: the single Windows executable, listening on SMTP `1025` and web/API `8025`.
- **Test data isolation** (replaces Testcontainers):
  - Vitest `globalSetup` creates a template database `identity_test_tpl_<runId>` and migrates it
    once; each test worker gets `CREATE DATABASE … TEMPLATE …` (fast copy) and drops it at the end.
    Leftovers older than 24 h are cleaned up on the next run.
  - Redis: tests use a dedicated logical database (`TEST_REDIS_URL`, e.g. `/15`; database 0 is
    refused) and a per-worker key prefix (`REDIS_KEY_PREFIX`), deleting only their own keys.
  - Mailpit: each test uses unique recipient addresses and reads/deletes only those messages, so
    tests never clear a developer's inbox.
  - Safety: test and setup scripts refuse to run against a non-local host or touch databases
    whose names do not start with `identity_test_` / `identity_e2e`.
- **Rationale**: the team chose not to run Docker on developer machines (Docker Desktop licensing
  and one less tool to install and support).
  Template databases keep the main benefit of Testcontainers (a clean, fully migrated database per
  run, real RLS and triggers) without containers.
- **Trade-offs**: every developer must install matching major versions (checked by
  `pnpm services:check`); test runs share one PostgreSQL server, so they need `CREATEDB` rights via
  `TEST_DATABASE_ADMIN_URL`.
- **Alternatives considered**: Testcontainers with Docker Desktop (licensing); Rancher Desktop or
  Podman (another tool for every developer to install and support); one shared test database with
  truncation between tests (slower, and parallel workers would interfere).

## R23. Open spec clarifications (raised, not yet answered)

The plan implements the spec **as written** for these; answers may change tasks:

1. Changing a user's email address (not in spec; not implemented).
2. Owner recovery when no active Admin exists (not implemented; platform support has no tooling).
3. Permanent user deletion / erasure and audit anonymization (not implemented; audit rows keep
   `actor_user_id` so a later anonymization can replace the person's name/email in one place).
4. Blocking free/personal or disposable email domains at sign-up (not implemented; any valid email
   accepted).
5. Session timeout values and "keep me signed in" (30 min / 12 h implemented as configuration).
6. Lockout policy alternative (see R10).
