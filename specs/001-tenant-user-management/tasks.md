---

description: "Task list for feature 001: Tenant and User Management"
---

# Tasks: Tenant and User Management

**Input**: Design documents from `specs/001-tenant-user-management/`

**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/openapi.yaml](./contracts/openapi.yaml), [quickstart.md](./quickstart.md)

**Tests**: REQUIRED. Constitution Principle IV (Test-First, NON-NEGOTIABLE). In every phase, test
tasks are listed before implementation tasks. **Each test task MUST be written, run, and observed
FAILING before any implementation task of the same phase starts.**

**Organization**: Tasks are grouped by user story so each story can be implemented, tested and
demonstrated independently.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on an unfinished task)
- **[Story]**: User story from spec.md (US1–US9); Setup, Foundational and Polish tasks have none
- Paths follow plan.md → Project Structure (`apps/api`, `apps/worker`, `apps/web`, `packages/*`)
- `data-model.md Entity.field` citations point to the canonical constraint; tasks state a
  constraint only where they add to or narrow it

## Before you start (environment, not tasks)

- Install Node.js 22 LTS, pnpm (via corepack), PostgreSQL 16, Redis 7 (in WSL2 or Memurai) and
  Mailpit, all locally (quickstart.md §1). No Docker is used on developer machines. Gitleaks is
  installed; run `git config core.hooksPath .githooks` once per clone.
- Secrets: the developer fills in `.env` themselves from `.env.example`. Claude must not read or
  write `.env`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Monorepo, shared tooling, local stack and CI.

- [ ] T001 Create the pnpm workspace root: `package.json` (scripts `dev`, `build`, `lint`, `typecheck`, `test:unit`, `test:integration`, `test:isolation`, `test:permissions`, `test:e2e`, `db:migrate`; `engines.node` `>=22 <23`), `pnpm-workspace.yaml` (`apps/*`, `packages/*`), `.nvmrc` (`22`), `.npmrc` (`engine-strict=true`)
- [ ] T002 [P] Add `.gitattributes` forcing LF line endings for `.githooks/*` and `*.sh` so the pre-commit hook keeps working on Windows checkouts
- [ ] T003 [P] Create shared TypeScript config `packages/config/tsconfig.base.json` (strict, ES2023, NodeNext) and `packages/config/package.json`
- [ ] T004 [P] Create Vitest presets `packages/config/vitest/unit.ts` and `packages/config/vitest/integration.ts` (integration: long timeouts, `forks` pool, `globalSetup` = `packages/db/test-support/global-setup.ts`)
- [ ] T005 Create base ESLint flat config `packages/config/eslint.config.js` (typescript-eslint strict, `no-console`, and `i18next/no-literal-string` for `apps/web/src/**` and `apps/worker/src/email/**` so user-facing text is externalized — FR-035)
- [ ] T006 Add the module-boundary rule to `packages/config/eslint.config.js`: files outside `apps/api/src/identity/**` may import identity code only from `apps/api/src/identity/public/**` (research R1, plan Structure Decision)
- [ ] T007 Add the data-access rules to `packages/config/eslint.config.js`: string literals matching `identity_auth.` are allowed only in `apps/api/src/identity/auth-lookup/**`; importing the raw client from `packages/db/src/client.ts` is allowed only in `packages/db/**`, `apps/api/src/identity/auth-lookup/**` and `apps/worker/**` (research R1, R3)
- [ ] T008 [P] Scaffold NestJS app `apps/api` (`package.json`, `tsconfig.json`, `src/main.ts`, `src/app.module.ts`, `vitest.config.ts` using `packages/config/vitest/*`)
- [ ] T009 [P] Scaffold worker app `apps/worker` (`package.json`, `tsconfig.json`, `src/main.ts`, `vitest.config.ts`)
- [ ] T010 [P] Scaffold React + Vite app `apps/web` (`package.json`, `tsconfig.json`, `vite.config.ts` proxying `/api` to `http://localhost:3000`, `index.html`, `src/main.tsx`)
- [ ] T011 [P] Scaffold `packages/db` (`package.json`, `tsconfig.json`, `drizzle.config.ts` reading `DATABASE_MIGRATION_URL`)
- [ ] T012 [P] Scaffold `packages/contracts` and copy `specs/001-tenant-user-management/contracts/openapi.yaml` to `packages/contracts/openapi.yaml` (the package copy becomes the source of truth)
- [ ] T013 [P] Create idempotent local database setup `packages/db/scripts/setup-local.ts` and root script `db:setup`: connects with `DATABASE_ADMIN_URL`, creates roles `app_migrator`, `app_api` (`NOBYPASSRLS`), `app_worker` per data-model.md §1 (passwords from environment) and databases `identity_dev` and `identity_e2e` owned by `app_migrator`; also root script `db:reset` (drop, recreate and migrate `identity_dev`); both refuse to run unless the host is `localhost`/`127.0.0.1`
- [ ] T014 [P] Create service check `scripts/check-services.ts` and root script `services:check`: verifies PostgreSQL major version 16, Redis-compatible server ≥ 7 (`INFO server`; WSL2 Redis or Memurai) and the Mailpit API are reachable, printing a fix hint for each failure
- [ ] T015 [P] Add every variable listed in quickstart.md §2 to `.env.example` with empty values and one-line comments (names only, never values)
- [ ] T016 [P] Create `.github/workflows/ci.yml` with jobs: gitleaks, lint, typecheck, unit, integration and e2e (PostgreSQL 16 and Redis 7 as GitHub-hosted service containers — on GitHub's runners only; Mailpit binary downloaded on the runner; same `db:setup` and test scripts as local), `pnpm audit --prod --audit-level high`, and `pnpm --filter contracts lint`
- [ ] T017 Write `packages/config/test/eslint-rules.test.ts` with fixture files proving the T006/T007 rules report violations and allow the permitted paths

**Checkpoint**: `pnpm install`, `pnpm lint`, `pnpm typecheck` succeed on the empty apps; `pnpm services:check` passes and `pnpm db:setup` creates the roles and databases.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Database with RLS, platform layer, sessions, authorization, audit, outbox, worker,
web shell and test harnesses. **⚠️ No user story work can begin until this phase is complete.**

### 2a. Database — test harness and tests first

- [ ] T018 Create Vitest global setup `packages/db/test-support/global-setup.ts` for the locally installed PostgreSQL: with `TEST_DATABASE_ADMIN_URL`, ensure the three roles exist, create template database `identity_test_tpl_<runId>` owned by `app_migrator` and run all migrations into it; on teardown drop every `identity_test_*_<runId>*` database; at start also drop leftover `identity_test_*` databases older than 24 h (timestamp in `runId`). Refuses to run unless the host is local and every name it touches starts with `identity_test_`
- [ ] T019 Create `packages/db/test-support/test-database.ts`: per Vitest worker, `CREATE DATABASE identity_test_<runId>_<workerId> TEMPLATE identity_test_tpl_<runId>` and return connection strings for `app_api`, `app_worker`, `app_migrator`; `truncateAll()` helper (as `app_migrator`) for tests that need an empty database
- [ ] T020 [P] Create `packages/db/test-support/test-redis.ts`: connects with `TEST_REDIS_URL`, refuses logical database 0 (must be a dedicated test DB index, e.g. `/15`), gives each worker the key prefix `test:<runId>:<workerId>:` for ioredis and BullMQ, and on teardown deletes only its own keys with `SCAN` + `DEL` (never `FLUSHDB`)
- [ ] T021 [P] Create `packages/config/test-support/mailpit.ts`: unique recipient per test (`<slug>-<runId>@example.test`), wait-for-message by recipient through `MAILPIT_API_URL`, extract link, delete only that recipient's messages (never clears the whole inbox)
- [ ] T022 Create fixtures `packages/db/test-support/fixtures.ts` (`createTenantWithOwner`, `createUser(role, status)`, `createInvitation`, `createLink`) inserting as `app_migrator`
- [ ] T023 Write `packages/db/test/rls.test.ts` (must fail until T038): as `app_api` with no `app.tenant_id` every tenant-owned table returns 0 rows and rejects inserts; with tenant A set, tenant B rows are invisible and cannot be inserted, updated or deleted; `pending_signups` is inaccessible directly; `app_api` cannot `SELECT` `outbox_messages`; `UPDATE`/`DELETE` on `audit_events` raises
- [ ] T024 [P] Write `packages/db/test/constraints.test.ts`: platform-wide unique `users.email_normalized`; one Owner per tenant (`users_one_owner_per_tenant`); deferred exactly-one-Owner trigger rejects a commit with zero Owners; Owner cannot be `deactivated`; one pending invitation per tenant+email; `one_time_links` purpose/subject checks and 32-byte `token_hash` (data-model.md §3.2–3.4)
- [ ] T025 [P] Write `packages/db/test/auth-functions.test.ts`: each `identity_auth.*` function finds records across tenants and returns only the columns listed in data-model.md §4; `app_api` cannot execute `identity_maint.*`; `app_worker` cannot read `users`, `invitations` or `audit_events`
- [ ] T026 [P] Write `packages/db/test/with-tenant.test.ts`: tenant setting is transaction-local and never leaks to the next transaction on the same pooled connection; calling without a tenant ID throws
- [ ] T027 [P] Write `packages/db/test/payload-cipher.test.ts`: AES-256-GCM round trip, tamper detection, wrong key fails, key loaded from `ENCRYPTION_KEY`

### 2b. Database — schema and migrations

- [ ] T028 [P] Drizzle schema `packages/db/src/schema/tenants.ts` per data-model.md `tenants.name`, `tenants.default_time_zone`, `tenants.status`
- [ ] T029 [P] Drizzle schema `packages/db/src/schema/users.ts` per data-model.md `users.email`, `users.email_normalized`, `users.name`, `users.role`, `users.status`, `users.time_zone`, `users.password_hash`, `users.email_verified_at`, `users.failed_login_count`, `users.failed_login_window_started_at`, `users.locked_until`, `users.deactivated_at`
- [ ] T030 [P] Drizzle schema `packages/db/src/schema/invitations.ts` per data-model.md `invitations.email_normalized`, `invitations.role`, `invitations.status`, `invitations.expires_at`, `invitations.accepted_at`, `invitations.accepted_user_id`, `invitations.revoked_at`
- [ ] T031 [P] Drizzle schema `packages/db/src/schema/one-time-links.ts` per data-model.md `one_time_links.purpose`, `one_time_links.user_id`, `one_time_links.invitation_id`, `one_time_links.token_hash`, `one_time_links.expires_at`
- [ ] T032 [P] Drizzle schema `packages/db/src/schema/audit-events.ts` per data-model.md `audit_events.actor_type`, `audit_events.action`, `audit_events.target_type`, `audit_events.outcome`, `audit_events.user_agent`, `audit_events.metadata`
- [ ] T033 [P] Drizzle schema `packages/db/src/schema/pending-signups.ts` per data-model.md `pending_signups.email_normalized`, `pending_signups.company_name`, `pending_signups.token_hash`, `pending_signups.token_expires_at`, `pending_signups.expires_at`
- [ ] T034 [P] Drizzle schema `packages/db/src/schema/platform-security-events.ts` per data-model.md `platform_security_events.action`, `platform_security_events.email_hmac`
- [ ] T035 [P] Drizzle schema `packages/db/src/schema/outbox-messages.ts` per data-model.md `outbox_messages.tenant_id`, `outbox_messages.kind`, `outbox_messages.payload`, `outbox_messages.status`
- [ ] T036 Generate `packages/db/migrations/0001_identity_tables.sql` with drizzle-kit and hand-add every CHECK constraint and index from data-model.md §3 (including `users_email_normalized_key`, `users_one_owner_per_tenant`, `invitations_one_pending_per_email`, `one_time_links_token_hash_key`) (depends on T028–T035)
- [ ] T037 Write `packages/db/migrations/0002_roles_grants.sql`: grants per data-model.md §1 and §3; additionally grant `DELETE` on `outbox_messages` to `app_worker` for the 30-day purge (extends data-model.md `outbox_messages` grants)
- [ ] T038 Write `packages/db/migrations/0003_rls.sql`: `ENABLE` + `FORCE ROW LEVEL SECURITY` and the standard `tenant_isolation` policy (data-model.md §2) on `tenants` (on `id`), `users`, `invitations`, `one_time_links`, `audit_events`; RLS with no `app_api` policy on `pending_signups`
- [ ] T039 Write `packages/db/migrations/0004_triggers.sql`: deferred constraint trigger `users_exactly_one_owner` and `audit_events_immutable` (allows changes only when `app.audit_purge = 'on'`) per data-model.md §3.2, §3.5
- [ ] T040 Write `packages/db/migrations/0005_identity_auth_functions.sql`: the five `identity_auth.*` `SECURITY DEFINER` functions per data-model.md §4 with pinned `search_path` and `EXECUTE` granted only to `app_api`
- [ ] T041 Write `packages/db/migrations/0006_identity_maint_functions.sql`: the four `identity_maint.*` functions per data-model.md §4 plus `purge_outbox()` (sent/dead rows older than 30 days), `EXECUTE` granted only to `app_worker`
- [ ] T042 Implement migration runner `packages/db/src/migrate.ts` and wire root script `db:migrate` (connects with `DATABASE_MIGRATION_URL`)
- [ ] T043 [P] Implement connection pools `packages/db/src/client.ts` (`createApiDb`, `createWorkerDb`)
- [ ] T044 Implement `withTenant(tenantId, fn)` and the `TenantTx` type in `packages/db/src/with-tenant.ts` (transaction + `set_config('app.tenant_id', …, true)`) — makes T026 pass
- [ ] T045 [P] Implement `packages/db/src/crypto/payload-cipher.ts` (AES-256-GCM) — makes T027 pass

### 2c. Contracts

- [ ] T046 [P] Add `generate` (openapi-typescript → `packages/contracts/src/generated.ts`) and `lint` (Redocly CLI) scripts to `packages/contracts/package.json`; export types from `packages/contracts/src/index.ts`
- [ ] T047 [P] Create response validator `apps/api/test/support/contract.ts` that checks every test response's status and body against `packages/contracts/openapi.yaml`

### 2d. API platform layer — tests first

- [ ] T048 [P] Write `apps/api/test/unit/platform/env.test.ts`: missing variables cause start-up failure listing variable **names only**; values never appear in the error
- [ ] T049 [P] Write `apps/api/test/unit/platform/log-masking.test.ts`: emails, names, passwords, tokens, cookies and `Authorization`/`X-CSRF-Token` headers are masked or removed; correlation, tenant and user IDs present (Principle VII, FR-032)
- [ ] T050 [P] Write `apps/api/test/unit/platform/problem-details.test.ts`: errors render as `application/problem+json` with `type`, `title`, `status`, `code`, `correlationId`; unknown errors become 500 without stack traces
- [ ] T051 [P] Write `apps/api/test/unit/platform/cursor.test.ts`: opaque keyset cursor encode/decode, tampered cursor → 400
- [ ] T052 [P] Write `apps/api/test/integration/platform/csrf-origin.test.ts`: authenticated non-GET without/with wrong `X-CSRF-Token` → 403; wrong `Origin` → 403; public POSTs check `Origin` only
- [ ] T053 [P] Write `apps/api/test/integration/platform/rate-limit.test.ts`: limits from research R10 return 429 with `Retry-After`, counted per IP and per email HMAC

### 2e. API platform layer — implementation

- [ ] T054 [P] Implement zod environment schema `apps/api/src/platform/config/env.ts` (all runtime variables from quickstart.md §2, including optional `REDIS_KEY_PREFIX`) — makes T048 pass
- [ ] T055 [P] Implement pino logger with redaction and masking serializers `apps/api/src/platform/logging/logger.ts` (nestjs-pino) — makes T049 pass
- [ ] T056 [P] Implement correlation ID middleware `apps/api/src/platform/correlation/correlation.middleware.ts` (accept or generate `X-Request-Id`, echo it, put it in log context)
- [ ] T057 [P] Implement OpenTelemetry bootstrap `apps/api/src/platform/telemetry/otel.ts` and metric instruments `apps/api/src/platform/telemetry/metrics.ts` (names from research R17)
- [ ] T058 [P] Implement problem classes `apps/api/src/platform/errors/problems.ts` and global filter `apps/api/src/platform/errors/problem-details.filter.ts` — makes T050 pass
- [ ] T059 [P] Implement Redis module `apps/api/src/platform/redis/redis.module.ts` (ioredis from `REDIS_URL`, applying `REDIS_KEY_PREFIX` when set so tests can isolate their keys)
- [ ] T060 [P] Implement zod validation pipe `apps/api/src/platform/validation/zod.pipe.ts` returning `validation-failed` problems with per-field codes
- [ ] T061 [P] Implement keyset cursor helper `apps/api/src/platform/pagination/cursor.ts` — makes T051 pass
- [ ] T062 Implement rate limiting `apps/api/src/platform/security/rate-limit.ts` and `@RateLimit()` decorator (rate-limiter-flexible on Redis) — makes T053 pass (depends on T059)

### 2f. Identity core — tests first

- [ ] T063 [P] Write `apps/api/test/unit/identity/shared.test.ts`: email normalization (trim, NFC, lowercase) and IANA time-zone validation per data-model.md §7
- [ ] T064 [P] Write `apps/api/test/unit/identity/token.test.ts`: 32-byte base64url tokens (43 chars), SHA-256 hashing, constant-time comparison
- [ ] T065 [P] Write `apps/api/test/unit/authz/permission-matrix.test.ts`: all 13 rows × 4 roles of the spec's Permission Matrix, including target-dependent rules (Admin vs Admin target, self-actions refused, Owner untouchable)
- [ ] T066 [P] Write `apps/api/test/integration/sessions/session-store.test.ts`: create stores only `sha256(sid)`; idle TTL 30 min refreshes on use; absolute 12 h cap; `revokeAll(userId)` deletes every session immediately; IDs rotate on login
- [ ] T067 [P] Write `apps/api/test/integration/audit/audit-writer.test.ts`: event committed with the business change, absent on rollback; metadata containing password/token/hash/session keys is rejected; platform writer stores `email_hmac`, never the address
- [ ] T068 [P] Write `apps/api/test/integration/outbox/outbox-writer.test.ts`: row inserted in the caller's transaction, payload encrypted, absent on rollback, `app_api` cannot read it back

### 2g. Identity core — implementation

- [ ] T069 [P] Implement `apps/api/src/identity/shared/email.ts` and `apps/api/src/identity/shared/time-zone.ts` — makes T063 pass
- [ ] T070 [P] Implement `apps/api/src/identity/tokens/token.ts` (generate, hash) — makes T064 pass
- [ ] T071 [P] Implement request-scoped `TenantContext` (AsyncLocalStorage) in `apps/api/src/identity/public/tenant-context.ts`
- [ ] T072 Implement Redis session store `apps/api/src/identity/sessions/session.store.ts` (keys per data-model.md §5; `create`, `touch`, `get`, `revoke`, `revokeAll`) — makes T066 pass (depends on T059)
- [ ] T073 Implement session guard `apps/api/src/identity/sessions/session.guard.ts` and decorators `@Public()`, `@CurrentActor()` in `apps/api/src/identity/public/decorators.ts`: reads `sid`, loads the user under RLS via `withTenant`, rejects non-active users, fills `TenantContext` (depends on T044, T071, T072)
- [ ] T074 Implement CSRF + Origin guard `apps/api/src/platform/security/csrf.guard.ts` using the session's `csrfToken` — makes T052 pass (depends on T072)
- [ ] T075 [P] Implement `apps/api/src/identity/authz/permission-matrix.ts` with every action in contract schema `Permission` — makes T065 pass
- [ ] T076 Implement `@Requires(action)` decorator and guard `apps/api/src/identity/authz/requires.guard.ts` (depends on T075)
- [ ] T077 Write and pass `apps/api/test/unit/authz/route-coverage.test.ts`: enumerates every Nest route and fails if any lacks `@Requires` or `@Public`, or if its `@Requires` differs from the contract's `x-permission` (the check that fails the build — FR-017)
- [ ] T078 [P] Implement audit writer `apps/api/src/identity/audit/audit.writer.ts` (writes into the given `TenantTx`; action list from data-model.md `audit_events.action`) — makes T067 tenant part pass
- [ ] T079 [P] Implement platform security writer `apps/api/src/identity/audit/platform-security.writer.ts` (HMAC with `PLATFORM_HMAC_KEY`) — makes T067 platform part pass
- [ ] T080 [P] Implement outbox writer `apps/api/src/identity/outbox/outbox.writer.ts` (encrypt with `packages/db/src/crypto/payload-cipher.ts`) — makes T068 pass
- [ ] T081 Implement the public facade `apps/api/src/identity/public/identity.service.ts` (current actor, current tenant ID, `withTenant` for other modules)
- [ ] T082 Create `apps/api/src/identity/identity.module.ts` registering guards, store, writers and the facade
- [ ] T083 Wire `apps/api/src/app.module.ts` and `apps/api/src/main.ts`: global prefix `/api/v1`, helmet, cookie parser, trust-proxy setting, global guards (session → CSRF → requires), problem filter, logger, OpenAPI docs at `/api/docs` from `packages/contracts/openapi.yaml`
- [ ] T084 Create API test bootstrap `apps/api/test/support/app.ts` (boots the Nest app against the worker's test database from `test-database.ts` and prefixed Redis from `test-redis.ts`; supertest agent with cookie and CSRF handling; outbox inspection helper that needs no Mailpit)
- [ ] T085 [P] Create `apps/api/test/support/actors.ts` (tenant with Owner/Admin/Marketer/Analyst; sign-in by creating sessions directly in the store)
- [ ] T086 [P] Create `apps/api/test/support/audit.ts` (`expectAuditEvent(tenantId, action, { actor, target, outcome })`, `expectNoSecretsInMetadata`)
- [ ] T087 Create tenant-isolation harness `apps/api/test/isolation/harness.ts` and `apps/api/test/isolation/registry.ts`: for each registered endpoint × record type, a tenant-A actor attempts read/list/update/delete of tenant-B records and must get 404 (or an empty list) with tenant-B data unchanged (SC-002)
- [ ] T088 [P] Create permission harness `apps/api/test/permissions/harness.ts`: table-driven cases `(row, role, target) → expected status` producing one named test per Permission Matrix cell (SC-003)

### 2h. Worker — tests first, then implementation

- [ ] T089 [P] Write `apps/worker/test/outbox-relay.test.ts`: pending rows picked with `SKIP LOCKED`, enqueued with `jobId = outbox id`, two relays never enqueue the same row twice
- [ ] T090 [P] Write `apps/worker/test/send-processor.test.ts` (local Mailpit via `packages/config/test-support/mailpit.ts`): message delivered with `Message-ID` from outbox ID; row becomes `sent` and `payload` NULL; transient failure retries with backoff; 8 failures → `dead`, payload NULL, metric incremented
- [ ] T091 [P] Implement worker config and logger `apps/worker/src/config.ts`, `apps/worker/src/logger.ts` (same masking rules as API)
- [ ] T092 [P] Implement `EmailProvider` interface `apps/worker/src/email/email-provider.ts` and SMTP implementation `apps/worker/src/email/smtp-provider.ts` (nodemailer; production provider pending — research R22)
- [ ] T093 [P] Implement template renderer `apps/worker/src/email/render.ts`, base layout `apps/worker/src/email/templates/layout.ts` and `apps/worker/src/email/locales/en/emails.json` (i18next; all text externalized — FR-035)
- [ ] T094 Implement outbox relay `apps/worker/src/outbox-relay/relay.ts` (2 s poll) — makes T089 pass
- [ ] T095 Implement send processor `apps/worker/src/email/send.processor.ts` (decrypt, render, send, mark; 8 attempts, exponential backoff from 10 s) — makes T090 pass
- [ ] T096 Wire `apps/worker/src/main.ts` (BullMQ queues `email` and `maintenance` with `REDIS_KEY_PREFIX` as the BullMQ prefix when set, graceful shutdown, metrics)

### 2i. Web shell — tests first, then implementation

- [ ] T097 [P] Set up web unit tests `apps/web/vitest.config.ts` + Testing Library and write `apps/web/src/lib/time.test.ts` (UTC ISO strings formatted in a given IANA zone — FR-034)
- [ ] T098 [P] Implement i18n `apps/web/src/i18n.ts` and `apps/web/src/locales/en/common.json`
- [ ] T099 [P] Implement typed API client `apps/web/src/api/client.ts` (openapi-fetch with `packages/contracts` types; sends `X-CSRF-Token`; maps problem details to typed errors)
- [ ] T100 [P] Implement `apps/web/src/lib/time.ts` — makes T097 pass
- [ ] T101 Implement session provider `apps/web/src/lib/session.tsx` (TanStack Query on `GET /auth/session`; exposes user, tenant, `permissions`, `csrfToken`) (depends on T099)
- [ ] T102 [P] Implement accessible base components with own styling on Radix primitives: `apps/web/src/components/button.tsx`, `text-field.tsx`, `dialog.tsx`, `select.tsx`, `alert.tsx`, `data-table.tsx` (labels, focus order, error announcement)
- [ ] T103 Implement router and protected workspace layout `apps/web/src/routes/router.tsx`, `apps/web/src/routes/workspace/layout.tsx` (navigation hides items using `permissions`; never enforces) (depends on T101, T102)
- [ ] T104 [P] Set up Playwright `apps/web/e2e/playwright.config.ts` (`webServer` starts api, worker and web pointed at `identity_e2e` and Redis key prefix `e2e:`), re-export the shared Mailpit helper in `apps/web/e2e/support/mailpit.ts`, and axe helper `apps/web/e2e/support/a11y.ts` (WCAG 2.1 AA rule set)
- [ ] T105 Create `apps/web/e2e/global-setup.ts`: drops and recreates `identity_e2e` from migrations and deletes `e2e:*` Redis keys before each E2E run (same local-host and name-prefix safety checks as T018)

**Checkpoint**: Foundation ready. All Phase 2 tests pass; `pnpm dev` serves an empty workspace shell; the worker delivers a manually inserted outbox row to Mailpit.

---

## Phase 3: User Story 1 — Sign up a new company (Priority: P1) 🎯 MVP

**Goal**: A person creates a company account; after verifying their email, the tenant exists and they are its Owner.

**Independent Test**: Sign up with a fresh email, follow the verification link, and confirm a new tenant exists with that person as its only user and Owner.

### Tests for User Story 1 ⚠️ write first — must FAIL before T114

- [ ] T106 [P] [US1] Write `apps/api/test/unit/passwords/password-policy.test.ts`: 12–128 characters (data-model.md §7 Password), common-list rejection, breached rejection, fail-open to local list when the breach check is unavailable
- [ ] T107 [P] [US1] Write `apps/api/test/unit/passwords/breach-check.test.ts`: only the 5-character SHA-1 prefix is sent, `Add-Padding: true` header set, 1.5 s timeout → "unavailable" result and metric
- [ ] T108 [P] [US1] Write `apps/api/test/unit/passwords/password-hasher.test.ts`: Argon2id with research R4 parameters, verify, `needsRehash` for old parameters
- [ ] T109 [P] [US1] Write `apps/api/test/integration/auth/signups.test.ts` for `POST /auth/signups`: scenario 1 (202 + `signup_verification` outbox row); scenario 4 (short/common password → 400 `validation-failed`); scenario 5 (registered email in any case → identical 202 body, `signup_existing_account_notice` outbox row, no new pending sign-up, `signup.existing_email` platform event); re-submit replaces token; 429 after the IP limit; still 202 when SMTP is down (FR-036); responses validated with `test/support/contract.ts`
- [ ] T110 [P] [US1] Write `apps/api/test/integration/auth/signup-resend.test.ts` for `POST /auth/signups/resend`: identical 202 for any email; new link invalidates the previous one; per-email rate limit
- [ ] T111 [P] [US1] Write `apps/api/test/integration/auth/verify-signup.test.ts` for `POST /auth/signups/verify`: scenario 3 (tenant created with `id` = pending sign-up ID, Owner user with `email_verified_at`, session cookie set, `Session` body); token older than 24 h → 410; reused token → 410; email became a user meanwhile → 409; two concurrent verifications → exactly one tenant; audit events `tenant.created` and `user.email_verified` written (FR-030)
- [ ] T112 [P] [US1] Write `apps/worker/test/email/signup-templates.test.ts`: both sign-up templates render from locale keys, link puts the token after `#`, no token in subject
- [ ] T113 [P] [US1] Write `apps/web/e2e/signup.spec.ts`: sign-up → Mailpit → verify → workspace as Owner; axe checks on sign-up, check-email and verify screens

### Implementation for User Story 1

- [ ] T114 [P] [US1] Add the common-password list `apps/api/src/identity/passwords/common-passwords.txt` and loader `apps/api/src/identity/passwords/common-passwords.ts` (confirm the list's licence first — research R5)
- [ ] T115 [P] [US1] Implement `apps/api/src/identity/passwords/breach-check.ts` (Pwned Passwords range API, `PWNED_PASSWORDS_ENABLED`) — makes T107 pass
- [ ] T116 [US1] Implement `apps/api/src/identity/passwords/password-policy.ts` per data-model.md §7 Password — makes T106 pass (depends on T114, T115)
- [ ] T117 [P] [US1] Implement `apps/api/src/identity/passwords/password-hasher.ts` (@node-rs/argon2) — makes T108 pass
- [ ] T118 [US1] Implement `apps/api/src/identity/auth-lookup/auth-lookup.repository.ts` with `emailInUse`, `upsertPendingSignup`, `takePendingSignup` (the only caller of these `identity_auth.*` functions)
- [ ] T119 [US1] Implement `apps/api/src/identity/auth/signup.service.ts`: normalize email, apply policy, hash, then either upsert pending sign-up + verification outbox row, or notice outbox row + platform event — same response either way (data-model.md `pending_signups.token_expires_at`, `pending_signups.expires_at`)
- [ ] T120 [US1] Implement `apps/api/src/identity/auth/verify-signup.service.ts`: take pending sign-up, create tenant and Owner in one `withTenant` transaction (data-model.md `users.role` = `owner`), write audit events, create session
- [ ] T121 [US1] Implement `apps/api/src/identity/auth/signup.controller.ts` (`POST /auth/signups`, `/auth/signups/resend`, `/auth/signups/verify`; `@Public`, `@RateLimit`, Origin check) — makes T109–T111 pass
- [ ] T122 [P] [US1] Add templates `apps/worker/src/email/templates/signup-verification.ts`, `apps/worker/src/email/templates/signup-existing-account-notice.ts` and their keys in `apps/worker/src/email/locales/en/emails.json` — makes T112 pass
- [ ] T123 [P] [US1] Build sign-up and check-email pages `apps/web/src/routes/signup.tsx`, `apps/web/src/routes/check-email.tsx` with strings in `apps/web/src/locales/en/auth.json` (time zone taken from the browser)
- [ ] T124 [US1] Build verify page `apps/web/src/routes/verify.tsx` (reads token from the URL fragment, posts it, handles 410/409, redirects to workspace) — makes T113 pass (depends on T123)

**Checkpoint**: Sign up with a fresh email, follow the verification link, and confirm a new tenant exists with that person as its only user and Owner.

---

## Phase 4: User Story 2 — Log in and out (Priority: P1) 🎯 MVP

**Goal**: Verified, active users sign in and out; repeated failures lock the account; idle sessions expire.

**Independent Test**: Log in with valid credentials and confirm the workspace loads; log out and confirm protected pages are no longer reachable; make 5 wrong attempts and confirm the lock.

### Tests for User Story 2 ⚠️ write first — must FAIL before T130

- [ ] T125 [P] [US2] Write `apps/api/test/unit/auth/lockout.test.ts`: 15-minute window, 5th failure sets `locked_until` +15 min, success and lock expiry reset counters (data-model.md `users.failed_login_count`, `users.failed_login_window_started_at`, `users.locked_until`)
- [ ] T126 [P] [US2] Write `apps/api/test/integration/auth/login.test.ts` for `POST /auth/login`: scenario 1 (any letter case, session cookie, `last_login_at` set, session ID rotated); scenario 3 (identical 401 `invalid-credentials` for unknown email and wrong password); scenario 4 (5 failures → 423 `account-locked`, correct password refused during the lock); unknown email also gets 423 after 5 tries (research R9); correct password for an unverified sign-up → 401 `email-not-verified` (Story 1, scenario 2); deactivated user refused (FR-013); 429 after the IP limit
- [ ] T127 [P] [US2] Write `apps/api/test/integration/auth/logout-session.test.ts`: scenario 2 (`POST /auth/logout` ends the session; reuse → 401); `GET /auth/session` returns user, tenant, `permissions`, `csrfToken`, expiry times; scenario 5 (idle > 30 min → 401); absolute 12 h → 401
- [ ] T128 [P] [US2] Write `apps/api/test/integration/auth/login-audit.test.ts`: `auth.login`, `auth.login_failed` (actor `anonymous`, known email), `auth.locked`, `auth.logout` written to the tenant's audit log; unknown-email failures go only to `platform_security_events` with `email_hmac` (FR-030)
- [ ] T129 [P] [US2] Write `apps/web/e2e/login.spec.ts`: log in, see workspace, log out, protected URL redirects to login; expired session shows a notice; axe check on the login screen

### Implementation for User Story 2

- [ ] T130 [US2] Add `findLoginCandidate` to `apps/api/src/identity/auth-lookup/auth-lookup.repository.ts`
- [ ] T131 [P] [US2] Implement `apps/api/src/identity/auth/lockout.ts` (single atomic `UPDATE … RETURNING` on the lock columns) — makes T125 pass
- [ ] T132 [P] [US2] Implement `apps/api/src/identity/auth/unknown-email-lock.ts` (Redis `login-fail:{emailHmac}` counter, data-model.md §5)
- [ ] T133 [P] [US2] Implement `apps/api/src/identity/auth/session.mapper.ts` (`Session` response, permissions from `permission-matrix.ts`)
- [ ] T134 [US2] Implement `apps/api/src/identity/auth/login.service.ts`: dummy Argon2 verify for unknown emails, lock checks, rehash on login, counters, session create/rotate, audit and platform events, `auth_logins_total`/`auth_lockouts_total` metrics
- [ ] T135 [US2] Implement `apps/api/src/identity/auth/auth.controller.ts` (`POST /auth/login`, `POST /auth/logout`, `GET /auth/session`) — makes T126–T128 pass
- [ ] T136 [P] [US2] Build login page `apps/web/src/routes/login.tsx` (generic error, lock message with retry time; strings in `apps/web/src/locales/en/auth.json`)
- [ ] T137 [US2] Build workspace home `apps/web/src/routes/workspace/home.tsx` with a logout control, and on 401 redirect to `/login?expired=1` in `apps/web/src/api/client.ts` — makes T129 pass

**Checkpoint**: Log in with valid credentials and confirm the workspace loads; log out and confirm protected pages are no longer reachable; make 5 wrong attempts and confirm the lock.

---

## Phase 5: User Story 3 — Tenant isolation (Priority: P1) 🎯 MVP

**Goal**: A user only ever sees and acts on their own tenant's data, even with guessed IDs or URLs.

**Independent Test**: Create two tenants; as a user of tenant A, attempt to read, list, change and delete every type of tenant B record this feature manages by direct identifier and URL. Every attempt must fail. (In the MVP this covers users, tenant and profile reads plus the database-level RLS tests; US4, US5, US8 and US9 add their records' write and list cases to the same suite.)

### Tests for User Story 3 ⚠️ write first — must FAIL before T142

- [ ] T138 [P] [US3] Write `apps/api/test/isolation/users-read.isolation.test.ts` (via the T087 harness): tenant-A Owner `GET /users/{tenant-B user id}` → 404; `GET /me` and `GET /tenant` never return tenant-B data (scenarios 1, 3)
- [ ] T139 [P] [US3] Write `apps/api/test/isolation/not-found-equivalence.test.ts`: response for another tenant's ID is identical (status, `code`, body shape, headers) to a random non-existent UUID (FR-015)
- [ ] T140 [P] [US3] Write `apps/api/test/permissions/user-list.permissions.test.ts`: Permission Matrix row "View user list and pending invitations" for `GET /users/{userId}` — Owner 200, Admin 200, Marketer 403, Analyst 403
- [ ] T141 [P] [US3] Write `apps/api/test/integration/users/get-user.test.ts`: `GET /users/{userId}`, `GET /me`, `GET /tenant` return contract-valid bodies with ISO-8601 UTC timestamps

### Implementation for User Story 3

- [ ] T142 [P] [US3] Implement `apps/api/src/identity/users/users.repository.ts` `findById` (accepts only `TenantTx`; explicit `tenant_id` filter in addition to RLS)
- [ ] T143 [P] [US3] Implement mappers `apps/api/src/identity/users/user.mapper.ts` and `apps/api/src/identity/tenant/tenant.mapper.ts` (never expose `password_hash` or lock fields)
- [ ] T144 [US3] Implement `apps/api/src/identity/users/users.controller.ts` `GET /users/{userId}` with `@Requires('user.list')`, not found → 404 `not-found` — makes T138–T140 pass for users
- [ ] T145 [P] [US3] Implement `apps/api/src/identity/profile/profile.controller.ts` `GET /me`
- [ ] T146 [P] [US3] Implement `apps/api/src/identity/tenant/tenant.repository.ts` and `apps/api/src/identity/tenant/tenant.controller.ts` `GET /tenant`
- [ ] T147 [US3] Register the US3 endpoints and record types in `apps/api/test/isolation/registry.ts` — makes T141 pass and keeps them in every future isolation run
- [ ] T148 [P] [US3] Build `apps/web/src/routes/not-found.tsx` and use it for unknown routes and 404 API responses

**Checkpoint**: Create two tenants; as a user of tenant A, attempt to read every tenant B record exposed so far by direct ID and URL; every attempt returns 404 and RLS tests pass.

> ### 🛑 MVP STOPPING POINT
> Setup + Foundational + US1 + US2 + US3 is the first releasable increment: companies can sign
> up, verify, log in and out, with lockout, expiring sessions, enforced isolation and audit
> events recorded. **Stop, run the full CI suite, demo, and review before starting US4.**

---

## Phase 6: User Story 4 — Invite users (Priority: P2)

**Goal**: Owners and Admins invite people by email with a role; invitees join via a 7-day link; pending invitations can be resent or revoked.

**Independent Test**: As an Owner, invite a new email as Marketer, accept the invitation from the email link, and confirm the new user can log in with the Marketer role.

### Tests for User Story 4 ⚠️ write first — must FAIL before T160

- [ ] T149 [P] [US4] Write `apps/api/test/unit/invitations/invitation-rules.test.ts`: allowed roles per inviter (data-model.md `invitations.role`; Admin cannot invite as Admin), 7-day expiry, existing pending invitation → resend
- [ ] T150 [P] [US4] Write `apps/api/test/integration/tokens/one-time-links.test.ts`: issuing a new link invalidates earlier active links of the same subject and purpose; two concurrent redemptions → one succeeds; expired link refused (data-model.md `one_time_links.expires_at`, `one_time_links.used_at`, `one_time_links.invalidated_at`)
- [ ] T151 [P] [US4] Write `apps/api/test/integration/invitations/create-invitation.test.ts` for `POST /invitations`: scenario 1 (201, pending, `invitation` outbox row); scenario 3 (409 `already-member`); scenario 4 (409 `email-not-invitable`, message names no tenant); scenario 8 (pending exists → 200 resend, no duplicate)
- [ ] T152 [P] [US4] Write `apps/api/test/integration/invitations/resend-revoke.test.ts`: scenario 5 (resend → new link, `expires_at` restarted, old link 410); scenario 6 (revoke → link 410); non-pending → 409 `invitation-not-pending`
- [ ] T153 [P] [US4] Write `apps/api/test/integration/invitations/list-invitations.test.ts`: `GET /invitations` with status filter and cursor pages; overdue pending shown as `expired`
- [ ] T154 [P] [US4] Write `apps/api/test/integration/auth/accept-invitation.test.ts` for `POST /auth/invitations/inspect` and `/accept`: scenario 2 (user created with chosen role, `email_verified_at` set, signed in); scenario 7 (expired/revoked/used → 410 `link-invalid`); password policy applies; email registered elsewhere meanwhile → 410
- [ ] T155 [P] [US4] Write `apps/api/test/permissions/invitations.permissions.test.ts`: rows "Invite as Admin", "Invite as Marketer or Analyst", "Resend or revoke an invitation" (Admin only for Marketer/Analyst invitations), and `GET /invitations` for row "View user list and pending invitations" — one test per cell
- [ ] T156 [P] [US4] Write `apps/api/test/isolation/invitations.isolation.test.ts`: tenant A cannot list, resend or revoke tenant B invitations (404, unchanged)
- [ ] T157 [P] [US4] Write `apps/api/test/integration/invitations/invitation-audit.test.ts`: `invitation.sent`, `invitation.resent`, `invitation.revoked`, `invitation.accepted` written with actor and target (FR-030)
- [ ] T158 [P] [US4] Write `apps/worker/test/email/invitation-template.test.ts`: renders tenant name, role and link with token after `#`
- [ ] T159 [P] [US4] Write `apps/web/e2e/invitations.spec.ts`: Owner invites Marketer → Mailpit → accept in a new context → signed in as Marketer; axe checks on invitations and accept-invitation screens

### Implementation for User Story 4

- [ ] T160 [P] [US4] Implement `apps/api/src/identity/tokens/one-time-link.service.ts` (issue with invalidation, conditional redeem) per data-model.md `one_time_links.token_hash`, `one_time_links.purpose` — makes T150 pass
- [ ] T161 [US4] Add `findLink(tokenHash, purpose)` to `apps/api/src/identity/auth-lookup/auth-lookup.repository.ts`
- [ ] T162 [P] [US4] Implement `apps/api/src/identity/invitations/invitations.repository.ts` per data-model.md `invitations.status`, `invitations.expires_at`, `invitations.email_normalized`
- [ ] T163 [P] [US4] Implement `apps/api/src/identity/invitations/invitation-rules.ts` — makes T149 pass
- [ ] T164 [US4] Implement `apps/api/src/identity/invitations/invitations.service.ts` (create/resend/revoke/list; member and other-tenant checks via `emailInUse`; outbox + audit in the same transaction)
- [ ] T165 [US4] Implement `apps/api/src/identity/invitations/invitations.controller.ts` (`GET/POST /invitations`, `POST /invitations/{id}/resend`, `POST /invitations/{id}/revoke`) — makes T151–T153, T155–T157 pass
- [ ] T166 [US4] Implement `apps/api/src/identity/auth/accept-invitation.service.ts` (redeem link, create user per data-model.md `users.role`, mark invitation accepted, audit, session)
- [ ] T167 [US4] Implement `apps/api/src/identity/auth/invitation-accept.controller.ts` (`POST /auth/invitations/inspect`, `/accept`) — makes T154 pass
- [ ] T168 [P] [US4] Add template `apps/worker/src/email/templates/invitation.ts` and its keys in `apps/worker/src/email/locales/en/emails.json` — makes T158 pass
- [ ] T169 [P] [US4] Build invitations page `apps/web/src/routes/workspace/invitations.tsx` and invite dialog `apps/web/src/components/invite-dialog.tsx` (role options from `permissions`), strings in `apps/web/src/locales/en/invitations.json`
- [ ] T170 [P] [US4] Build accept page `apps/web/src/routes/accept-invite.tsx` (token from URL fragment; inspect, then name + password form) — with T169 makes T159 pass
- [ ] T171 [US4] Register invitation endpoints and records in `apps/api/test/isolation/registry.ts`

**Checkpoint**: As an Owner, invite a new email as Marketer, accept the invitation from the email link, and confirm the new user can log in with the Marketer role.

---

## Phase 7: User Story 5 — Manage users (Priority: P2)

**Goal**: Owners and Admins list users, change roles, deactivate and reactivate within their limits; tenant settings are editable.

**Independent Test**: As an Owner, change a Marketer to Analyst, deactivate them, confirm they are signed out and cannot log in, then reactivate them and confirm they can log in again.

### Tests for User Story 5 ⚠️ write first — must FAIL before T182

- [ ] T172 [P] [US5] Write `apps/api/test/unit/users/user-rules.test.ts`: no self role change or self deactivation; Owner untouchable; Admin limited to Marketer/Analyst targets and roles (data-model.md `users.role`, `users.status`)
- [ ] T173 [P] [US5] Write `apps/api/test/integration/users/list-users.test.ts`: scenario 1 (name, email, role, status, last login; status filter; cursor pages)
- [ ] T174 [P] [US5] Write `apps/api/test/integration/users/change-role.test.ts`: scenario 2 (Owner changes role; the target's very next request uses the new role — FR-018); scenario 3 (Admin cannot change Owner/Admin or grant Admin → 403); scenario 5 (Owner role cannot be changed)
- [ ] T175 [P] [US5] Write `apps/api/test/integration/users/deactivate.test.ts`: scenario 4 (all sessions end immediately; next request 401; login refused — SC-005); scenario 5 (Owner cannot be deactivated); scenario 6 (reactivated user logs in with existing password); self-deactivation refused
- [ ] T176 [P] [US5] Write `apps/api/test/integration/tenant/update-tenant.test.ts`: `PATCH /tenant` updates name and default time zone (data-model.md `tenants.name`, `tenants.default_time_zone`); invalid values → 400
- [ ] T177 [P] [US5] Write `apps/api/test/permissions/users.permissions.test.ts`: rows "View user list" (`GET /users`), "Change role to or from Admin", "Change role between Marketer and Analyst", "Deactivate / reactivate an Admin", "Deactivate / reactivate a Marketer or Analyst", "Deactivate the Owner or change Owner's role" — one test per cell
- [ ] T178 [P] [US5] Write `apps/api/test/permissions/tenant-settings.permissions.test.ts`: row "Edit tenant settings" — one test per role
- [ ] T179 [P] [US5] Write `apps/api/test/isolation/users-write.isolation.test.ts`: tenant A cannot list, change role of, deactivate or reactivate tenant B users, nor alter tenant B's settings (404, unchanged)
- [ ] T180 [P] [US5] Write `apps/api/test/integration/users/user-admin-audit.test.ts`: `user.role_changed` (with from/to roles), `user.deactivated`, `user.reactivated`, `tenant.updated` written (FR-030)
- [ ] T181 [P] [US5] Write `apps/web/e2e/users.spec.ts`: Owner changes role, deactivates, reactivates; deactivated user's open session is signed out on next click; axe checks on users and settings screens

### Implementation for User Story 5

- [ ] T182 [P] [US5] Implement `apps/api/src/identity/users/user-rules.ts` — makes T172 pass
- [ ] T183 [US5] Extend `apps/api/src/identity/users/users.repository.ts` with `list` (keyset cursor, status filter), `updateRole`, `setStatus` per data-model.md `users.status`, `users.deactivated_at`
- [ ] T184 [US5] Implement `apps/api/src/identity/users/users.service.ts` (rules check after loading target under RLS; `revokeAll` on deactivation; audit in the same transaction)
- [ ] T185 [US5] Extend `apps/api/src/identity/users/users.controller.ts` with `GET /users`, `PUT /users/{id}/role`, `POST /users/{id}/deactivate`, `POST /users/{id}/reactivate` — makes T173–T175, T177, T179, T180 pass
- [ ] T186 [P] [US5] Implement `apps/api/src/identity/tenant/tenant.service.ts` and `PATCH /tenant` in `apps/api/src/identity/tenant/tenant.controller.ts` — makes T176, T178 pass
- [ ] T187 [P] [US5] Build users page `apps/web/src/routes/workspace/users.tsx` and row actions `apps/web/src/components/user-actions.tsx` (times in the viewer's zone), strings in `apps/web/src/locales/en/users.json`
- [ ] T188 [P] [US5] Build settings page `apps/web/src/routes/workspace/settings.tsx`, strings in `apps/web/src/locales/en/settings.json` — with T187 makes T181 pass
- [ ] T189 [US5] Register user write endpoints and tenant update in `apps/api/test/isolation/registry.ts`

**Checkpoint**: As an Owner, change a Marketer to Analyst, deactivate them, confirm they are signed out and cannot log in, then reactivate them and confirm they can log in again.

---

## Phase 8: User Story 6 — Password reset (Priority: P2)

**Goal**: A user who forgot their password resets it with a 1-hour, single-use emailed link, without the response revealing whether the email exists.

**Independent Test**: Request a reset for a registered email, use the link to set a new password, log in with it, and confirm the old password and the used link no longer work.

### Tests for User Story 6 ⚠️ write first — must FAIL before T195

- [ ] T190 [P] [US6] Write `apps/api/test/integration/auth/password-reset-request.test.ts` for `POST /auth/password-resets`: scenario 1 (identical 202 for registered and unknown emails); scenario 2 (`password_reset` outbox row, link valid 1 h); scenario 5 (deactivated user: same 202, no link); a new request invalidates the previous link; per-IP and per-email limits
- [ ] T191 [P] [US6] Write `apps/api/test/integration/auth/password-reset-complete.test.ts` for `POST /auth/password-resets/complete`: scenario 3 (password changed, link unusable, all sessions ended, lock cleared — FR-027); scenario 4 (older than 1 h or reused → 410); password policy applies
- [ ] T192 [P] [US6] Write `apps/api/test/integration/auth/password-reset-audit.test.ts`: `password.reset_requested` and `password.reset_completed` written (FR-030); nothing written for unknown emails beyond the platform log
- [ ] T193 [P] [US6] Write `apps/worker/test/email/password-reset-template.test.ts`: link with token after `#`, states the 1-hour validity
- [ ] T194 [P] [US6] Write `apps/web/e2e/password-reset.spec.ts`: request → Mailpit → set new password → log in; old link refused; axe checks on forgot-password and reset-password screens

### Implementation for User Story 6

- [ ] T195 [US6] Implement `apps/api/src/identity/auth/password-reset.service.ts` (request via `findLoginCandidate`, link issue through `one-time-link.service.ts` with 1 h expiry per data-model.md `one_time_links.expires_at`; complete: policy, hash, reset lock fields, `revokeAll`, audit)
- [ ] T196 [US6] Implement `apps/api/src/identity/auth/password-reset.controller.ts` (`POST /auth/password-resets`, `/complete`; `@Public`, `@RateLimit`) — makes T190–T192 pass
- [ ] T197 [P] [US6] Add template `apps/worker/src/email/templates/password-reset.ts` and keys in `apps/worker/src/email/locales/en/emails.json` — makes T193 pass
- [ ] T198 [P] [US6] Build `apps/web/src/routes/forgot-password.tsx` and `apps/web/src/routes/reset-password.tsx` (token from URL fragment), strings in `apps/web/src/locales/en/auth.json` — makes T194 pass

**Checkpoint**: Request a reset for a registered email, use the link to set a new password, log in with it, and confirm the old password and the used link no longer work.

---

## Phase 9: User Story 7 — Profile (Priority: P3)

**Goal**: Users update their own name, time zone and password (current password required).

**Independent Test**: Change name and time zone and confirm timestamps display in the new zone; change password with the current password and log in with the new one.

### Tests for User Story 7 ⚠️ write first — must FAIL before T204

- [ ] T199 [P] [US7] Write `apps/api/test/integration/profile/update-profile.test.ts`: scenario 1 (`PATCH /me` saves name and time zone per data-model.md `users.name`, `users.time_zone`); invalid zone → 400
- [ ] T200 [P] [US7] Write `apps/api/test/integration/profile/change-password.test.ts`: scenario 2 (`POST /me/password` changes it; other sessions end, current one stays); scenario 3 (wrong current password → 403 `current-password-incorrect`); password policy applies
- [ ] T201 [P] [US7] Write `apps/api/test/permissions/profile.permissions.test.ts`: row "Edit own profile and password" — all four roles allowed
- [ ] T202 [P] [US7] Write `apps/api/test/integration/profile/profile-audit.test.ts`: `profile.updated` and `password.changed` written (FR-030)
- [ ] T203 [P] [US7] Write `apps/web/e2e/profile.spec.ts`: change time zone → audit/user list times shown in the new zone; change password → log in with it; axe check on the profile screen

### Implementation for User Story 7

- [ ] T204 [US7] Add `revokeOthers(userId, keepSessionHash)` to `apps/api/src/identity/sessions/session.store.ts`
- [ ] T205 [US7] Implement `apps/api/src/identity/profile/profile.service.ts` (update profile; change password: verify current, policy, hash, `revokeOthers`, audit)
- [ ] T206 [US7] Extend `apps/api/src/identity/profile/profile.controller.ts` with `PATCH /me` and `POST /me/password` — makes T199–T202 pass
- [ ] T207 [P] [US7] Build profile page `apps/web/src/routes/workspace/profile.tsx` and `apps/web/src/components/time-zone-select.tsx`, strings in `apps/web/src/locales/en/profile.json` — makes T203 pass

**Checkpoint**: Change name and time zone and confirm timestamps display in the new zone; change password with the current password and log in with the new one.

---

## Phase 10: User Story 8 — Transfer ownership (Priority: P3)

**Goal**: The Owner transfers ownership to an active Admin; the former Owner becomes an Admin.

**Independent Test**: As Owner, transfer to an Admin; confirm roles are swapped and the tenant still has exactly one Owner.

### Tests for User Story 8 ⚠️ write first — must FAIL before T213

- [ ] T208 [P] [US8] Write `apps/api/test/integration/tenant/ownership-transfer.test.ts`: scenario 1 (roles swapped in one step; password re-entry required, wrong password → 403); scenario 2 (target not an active Admin → 409 `target-not-active-admin`); concurrent transfer and target deactivation → still exactly one active Owner (FR-016)
- [ ] T209 [P] [US8] Write `apps/api/test/permissions/ownership.permissions.test.ts`: row "Transfer ownership" — Owner allowed, Admin/Marketer/Analyst 403 (scenario 3)
- [ ] T210 [P] [US8] Write `apps/api/test/isolation/ownership.isolation.test.ts`: transfer to a tenant-B user ID → 404, nothing changes in either tenant
- [ ] T211 [P] [US8] Write `apps/api/test/integration/tenant/ownership-audit.test.ts`: `ownership.transferred` written with both users (FR-030)
- [ ] T212 [P] [US8] Write `apps/web/e2e/ownership.spec.ts`: Owner transfers from settings; former Owner sees Admin navigation; axe check on the transfer dialog

### Implementation for User Story 8

- [ ] T213 [US8] Implement `apps/api/src/identity/tenant/ownership.service.ts` (one transaction, `SELECT … FOR UPDATE` both rows, demote then promote per data-model.md `users.role`, audit)
- [ ] T214 [US8] Add `POST /tenant/ownership-transfer` to `apps/api/src/identity/tenant/tenant.controller.ts` — makes T208–T211 pass
- [ ] T215 [P] [US8] Build `apps/web/src/components/transfer-ownership-dialog.tsx` and add it to `apps/web/src/routes/workspace/settings.tsx` (Owner only) — makes T212 pass

**Checkpoint**: As Owner, transfer to an Admin; confirm roles are swapped and the tenant still has exactly one Owner.

---

## Phase 11: User Story 9 — Audit log (Priority: P3)

**Goal**: Owners and Admins view, filter and page through their tenant's security events.

**Independent Test**: Perform a login, a failed login, an invitation and a role change, then confirm each appears in the audit log with actor, action, target and time.

### Tests for User Story 9 ⚠️ write first — must FAIL before T221

- [ ] T216 [P] [US9] Write `apps/api/test/integration/audit/list-audit-events.test.ts`: scenario 1 (newest first; actor, action, target, time, IP); scenario 3 (filter by action, actor, date range; cursor pages; limit ≤ 200); no secret keys ever present in `metadata`
- [ ] T217 [P] [US9] Write `apps/api/test/permissions/audit.permissions.test.ts`: row "View audit log" — Owner/Admin 200, Marketer/Analyst 403 (scenario 2)
- [ ] T218 [P] [US9] Write `apps/api/test/isolation/audit.isolation.test.ts`: tenant A's list never contains tenant B events, including when filtering by a tenant-B `actorUserId`
- [ ] T219 [P] [US9] Write `apps/api/test/integration/audit/audit-actions-coverage.test.ts`: the contract's `AuditAction` enum, the writer's action list and the FR-030 event list are identical, and each action is asserted by at least one story's audit test
- [ ] T220 [P] [US9] Write `apps/web/e2e/audit-log.spec.ts`: events listed with times in the viewer's zone, filters work, pagination works; axe check on the audit screen

### Implementation for User Story 9

- [ ] T221 [US9] Implement `apps/api/src/identity/audit/audit.repository.ts` (keyset on `(occurred_at desc, id desc)` per data-model.md `audit_events.occurred_at`; filters)
- [ ] T222 [P] [US9] Implement `apps/api/src/identity/audit/audit.mapper.ts` (actor name and target label lookups under RLS)
- [ ] T223 [US9] Implement `apps/api/src/identity/audit/audit.controller.ts` `GET /audit-events` with `@Requires('audit.view')` — makes T216–T219 pass
- [ ] T224 [P] [US9] Build `apps/web/src/routes/workspace/audit-log.tsx` (filters, pagination, local times), strings in `apps/web/src/locales/en/audit.json` — makes T220 pass

**Checkpoint**: Perform a login, a failed login, an invitation and a role change, then confirm each appears in the audit log with actor, action, target and time.

---

## Phase 12: Polish & Cross-Cutting Concerns

**Purpose**: Maintenance jobs and whole-feature verification against the success criteria.

- [ ] T225 [P] Write `apps/worker/test/maintenance.test.ts` (must fail before T226): overdue pending invitations become `expired` and their links invalidated; pending sign-ups past 7 days purged; links older than 30 days purged; sent/dead outbox rows older than 30 days purged; audit and platform events older than the retention (≥ 1 year) purged and nothing newer touched
- [ ] T226 Implement daily repeatable jobs `apps/worker/src/maintenance/maintenance.jobs.ts` calling the `identity_maint.*` functions — makes T225 pass
- [ ] T227 [P] Write `apps/web/e2e/sc-001.spec.ts`: sign-up → verify → invite → accept → teammate login, asserting total time < 5 minutes (SC-001)
- [ ] T228 [P] Write `apps/web/e2e/a11y.spec.ts`: axe WCAG 2.1 AA scan of all 13 screens (sign-up, check-email, verify, login, forgot-password, reset-password, accept-invite, workspace home, users, invitations, profile, settings, audit log) plus keyboard-only navigation of each form
- [ ] T229 [P] Write `apps/api/test/integration/auth/enumeration-timing.test.ts`: login, sign-up and reset for known vs unknown emails return identical status, body and headers, with median timing difference < 50 ms over 50 samples (SC-007)
- [ ] T230 [P] Write `apps/worker/test/delivery-latency.test.ts`: burst of 200 outbox rows → 95% delivered to Mailpit within 60 s (SC-004)
- [ ] T231 [P] Write `apps/api/test/integration/logging/pii-masking.test.ts`: capture all API and worker log lines during a full sign-up/invite/reset flow and assert no email address, name, password, token or session ID appears (Principle VII, FR-032)
- [ ] T232 [P] Write `apps/api/test/contract/contract-coverage.test.ts`: every `operationId` in `packages/contracts/openapi.yaml` is implemented by exactly one route and exercised by at least one validated test response (FR-033)
- [ ] T233 [P] Add performance smoke script `apps/api/test/perf/smoke.ts` (autocannon): authenticated GET p95 < 300 ms and login p95 < 1 s against the local services (plan Performance Goals)
- [ ] T234 Add sign-up funnel metrics `signup_started_total` and `signup_verified_total` in `apps/api/src/identity/auth/signup.service.ts` and `apps/api/src/identity/auth/verify-signup.service.ts` so the first-attempt completion rate can be measured (SC-006)
- [ ] T235 Run every step of `specs/001-tenant-user-management/quickstart.md` on a clean clone and correct any drift in that file

---

## Deferred pending clarification

No tasks are generated for these; answers to the open questions (research.md R23) will add or
change tasks:

- Changing a user's email address (who may change it, re-verification, notifying the old address)
- Owner recovery when no active Admin exists
- Permanent user deletion / erasure requests and anonymization of their audit history
- Blocking free/personal or disposable email domains at sign-up
- Session timeout values and "keep me signed in" — implemented as configurable 30 min / 12 h per spec (T072); may change values only
- Lockout policy alternative — implemented per spec FR-010 (T131); may change behaviour

Also not tasked (decisions pending, research R22): production email provider, cloud hosting and
secret manager.

---

## Dependencies & Execution Order

### Phase dependencies

- **Phase 1 Setup**: no dependencies.
- **Phase 2 Foundational**: depends on Setup; **blocks every user story**.
- **US1, US2, US3 (P1)**: start after Foundational. US2 reuses the sign-up flow only for its
  "unverified sign-up" test case (T126) — the rest is independent. US3 is independent of US1/US2
  (it uses fixtures, not the sign-up flow).
- **US4–US9**: start after Foundational; each is independently testable using fixtures.
  - US4 and US6 both use `one-time-link.service.ts` (T160) — US6 depends on T160.
  - US7's `revokeOthers` (T204) extends the session store; no conflict with other stories.
  - US8 extends `tenant.controller.ts`, also touched by US3 (T146) and US5 (T186) — do these
    sequentially.
  - US9 reads events produced by any story; its coverage test T219 passes only once all FR-030
    events are produced (US1, US2, US4–US8).
- **Polish**: after the stories it verifies (T227 needs US1, US2, US4; T228 needs all screens).

### Parallel opportunities after Foundational

- US1, US2 and US3 can run in parallel by different developers (different controllers and pages;
  the only shared file is `auth-lookup.repository.ts`, edited in T118 then T130 — sequence those).
- After the MVP: US4, US5 and US7 in parallel; US6 after T160; US8 after US5's T186; US9 any time.

### Within each story

1. Test tasks (all `[P]`) → run them and confirm they **fail**.
2. Domain rules and repositories → services → controllers → web pages.
3. Register new endpoints in the isolation registry.
4. Checkpoint: run the story's Independent Test and the full isolation and permission suites.

---

## Parallel Example: User Story 1

```text
# All US1 tests together (they must fail first):
T106 apps/api/test/unit/passwords/password-policy.test.ts
T107 apps/api/test/unit/passwords/breach-check.test.ts
T108 apps/api/test/unit/passwords/password-hasher.test.ts
T109 apps/api/test/integration/auth/signups.test.ts
T110 apps/api/test/integration/auth/signup-resend.test.ts
T111 apps/api/test/integration/auth/verify-signup.test.ts
T112 apps/worker/test/email/signup-templates.test.ts
T113 apps/web/e2e/signup.spec.ts

# Then independent building blocks together:
T114 common-passwords   T115 breach-check   T117 password-hasher
T122 worker templates   T123 sign-up + check-email pages
```

## Parallel Example: User Story 4

```text
T149–T159 (all tests) in parallel → confirm failing
T160 one-time-link.service   T162 invitations.repository   T163 invitation-rules
T168 invitation template     T169 invitations page         T170 accept page
```

---

## Implementation Strategy

### MVP first (Setup + Foundational + US1 + US2 + US3)

1. Phase 1 Setup → Phase 2 Foundational (largest phase; isolation, permission and audit
   machinery are built once here).
2. US1 sign-up → US2 login → US3 isolation.
3. **🛑 Stop at the MVP stopping point**: full CI green, demo sign-up/login, review isolation
   results.

### Incremental delivery

4. US4 invitations + US5 user management (P2) → demo team onboarding.
5. US6 password reset (P2).
6. US7 profile, US8 ownership transfer, US9 audit log view (P3).
7. Polish: maintenance jobs and success-criteria verification (SC-001, SC-004, SC-007, a11y,
   performance, quickstart).

---

## Requirement Coverage

| Requirement | Tasks |
|-------------|-------|
| FR-001 Sign-up creates tenant after verification | T109, T111, T119, T120, T121, T123, T124 |
| FR-002 Verification link 24 h, single use, resend | T110, T111, T119, T121 |
| FR-003 Creator becomes Owner | T111, T120 |
| FR-004 Platform-wide unique normalized email | T024, T036, T063, T069, T109 |
| FR-005 One tenant per user | T024, T029, T036 |
| FR-006 Password policy (12+, common, breached) | T106, T107, T114, T115, T116, T109, T154, T191, T200 |
| FR-007 Sign-up does not reveal registration | T109, T119, T229 |
| FR-008 Log in / log out | T126, T127, T134, T135, T136, T137 |
| FR-009 Generic login failure | T126, T134 |
| FR-010 Lockout 5 / 15 min | T125, T126, T131, T132, T134 |
| FR-011 Session 30 min idle / 12 h absolute | T066, T072, T127 |
| FR-012 Revoke sessions on deactivate/reset/change | T066, T072, T175, T184, T191, T195, T200, T204 |
| FR-013 Unverified/deactivated/locked cannot log in | T073, T126, T134 |
| FR-014 Every record and action tenant-scoped | T023, T038, T044, T073, T087, T138, T156, T179, T210, T218 |
| FR-015 Other tenant's records answered as not found | T138, T139, T144 |
| FR-016 Exactly one Owner | T024, T036, T039, T208, T213 |
| FR-017 Permission Matrix enforced in UI and API | T065, T075, T076, T077, T088, T103, T140, T155, T177, T178, T201, T209, T217 |
| FR-018 Role change effective on next action | T073, T174 |
| FR-019 Invite with role; 7-day single-use link | T149, T150, T151, T160, T164, T165 |
| FR-020 Member / other-tenant invite rejection | T151, T164 |
| FR-021 List, resend, revoke invitations | T152, T153, T164, T165, T169 |
| FR-022 Accept sets name + password, verifies email | T154, T166, T167, T170 |
| FR-023 User list fields | T173, T183, T185, T187 |
| FR-024 Deactivate/reactivate limits; no self; Owner protected | T172, T175, T182, T184 |
| FR-025 Reset link 1 h, single use, new invalidates old | T190, T191, T195 |
| FR-026 Reset response identical | T190, T195, T229 |
| FR-027 Reset clears lock | T191, T195 |
| FR-028 Profile name/time zone/password | T199, T200, T205, T206, T207 |
| FR-029 Ownership transfer | T208, T213, T214, T215 |
| FR-030 Audit events recorded | T067, T078, T079, T111, T128, T157, T180, T192, T202, T211, T219 |
| FR-031 View/filter/page audit log; immutable | T023, T039, T216, T221, T223, T224 |
| FR-032 No secrets in audit or logs | T049, T055, T067, T231 |
| FR-033 Everything via documented versioned API | T012, T046, T047, T083, T232 |
| FR-034 UTC storage, user-zone display | T028–T035, T069, T097, T100, T203, T220 |
| FR-035 Externalized text; WCAG 2.1 AA | T005, T093, T098, T102, T228 |
| FR-036 Emails never delay requests | T068, T080, T089, T090, T094, T095, T109 |
| SC-001 Sign-up → teammate login < 5 min | T227, T235 |
| SC-002 Zero cross-tenant access | T023, T087, T138, T139, T156, T179, T210, T218 |
| SC-003 Every Permission Matrix cell tested | T065, T077, T088, T140, T155, T177, T178, T201, T209, T217 |
| SC-004 95% emails within 1 minute | T230 |
| SC-005 Deactivation effective on next action | T175 |
| SC-006 90% complete sign-up first attempt (measurable) | T234 |
| SC-007 No enumeration via messages or timing | T109, T126, T190, T229 |
| SC-008 Events in audit log within 1 minute | T067 (same-transaction write), T219 |

Permission Matrix rows → test tasks: view user list (T140, T155, T177); invite as Admin (T155);
invite as Marketer/Analyst (T155); resend/revoke (T155); change role to/from Admin (T177); change
Marketer↔Analyst (T177); deactivate/reactivate Admin (T177); deactivate/reactivate
Marketer/Analyst (T177); edit tenant settings (T178); view audit log (T217); transfer ownership
(T209); edit own profile (T201); Owner untouchable (T177).

---

## Notes

- `[P]` = different files, no dependency on an unfinished task.
- Never start an implementation task while its phase's tests have not been seen failing.
- Commit after each task or small group; the Gitleaks pre-commit hook must pass (never bypass it).
- New environment variables go into `.env.example` (names only); real values only in your `.env`.
- Stop at each Checkpoint to run the story's Independent Test plus the isolation and permission suites.
