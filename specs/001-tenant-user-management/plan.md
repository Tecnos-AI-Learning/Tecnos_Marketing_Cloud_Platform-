# Implementation Plan: Tenant and User Management

**Branch**: `001-tenant-user-management` | **Date**: 2026-12-21 | **Spec**: [spec.md](./spec.md)

**Note**: This template is filled in by the `/speckit-plan` command; its definition describes the execution workflow.

## Summary

Build the platform's identity foundation: company sign-up with email verification, login/logout
with lockout and expiring sessions, four roles (Owner, Admin, Marketer, Analyst) enforced by a
single Permission Matrix, invitations, user management, password reset, profile, ownership
transfer, and an append-only security audit log — all strictly tenant-isolated.

Technical approach: a TypeScript pnpm monorepo with a NestJS modular-monolith API (`identity`
module), a BullMQ worker for email and maintenance, and a React web app that uses only the public
`/api/v1` REST API defined first in OpenAPI 3.1. PostgreSQL 16 with Row-Level Security keyed on a
transaction-local tenant setting gives a second, fail-closed isolation layer under the
application's tenant context. Opaque server-side sessions live in Redis for immediate revocation.
Emails leave through a transactional outbox so they are sent only for committed changes and never
inside a request. See [research.md](./research.md) for every decision and alternative.

## Technical Context

**Language/Version**: TypeScript 5.x on Node.js 22 LTS (API, worker, tooling); TypeScript + React 19 in the browser

**Primary Dependencies**: NestJS 11, Drizzle ORM + drizzle-kit, BullMQ, ioredis, @node-rs/argon2, zod, nestjs-pino, OpenTelemetry SDK, rate-limiter-flexible, nodemailer (SMTP provider); web: Vite, React Router, TanStack Query, react-i18next, Radix UI Primitives, react-hook-form, openapi-fetch / openapi-typescript

**Storage**: PostgreSQL 16 (system of record, RLS); Redis 7 (sessions, rate limits, BullMQ queues)

**Testing**: Vitest (unit + integration) against the locally installed PostgreSQL and Redis, with a throw-away database per test worker cloned from a migrated template and per-worker Redis key prefixes (research R24); Playwright + @axe-core/playwright (E2E, WCAG 2.1 AA); Mailpit HTTP API for email assertions

**Target Platform**: Cloud hosting (decision pending); evergreen desktop browsers; local development on Windows with natively installed PostgreSQL 16, Redis 7 (in WSL2 or Memurai) and Mailpit — no Docker on developer machines

**Project Type**: Web application — API + background worker + SPA in one monorepo

**Performance Goals**: authenticated API p95 < 300 ms; login/sign-up p95 < 1 s (dominated by Argon2id ~50–100 ms); transactional email queued → delivered to provider within 60 s for 95% (SC-004); outbox relay lag < 5 s

**Constraints**: zero cross-tenant access (SC-002); no email or slow external work inside a request (Principle V); credentials only from environment variables (Principle VI); personal data masked in logs; WCAG 2.1 AA; all UI and email text externalized; timestamps UTC in storage

**Scale/Scope**: initial target 1,000 tenants / 50,000 users, designed to 10,000 tenants / 500,000 users without schema change; ~20 API endpoints; ~12 web screens (sign-up, verify, login, forgot/reset password, accept invitation, workspace shell, users, invitations, profile, tenant settings, audit log)

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| # | Principle / rule | How this plan complies | Pre | Post |
|---|------------------|------------------------|-----|------|
| I | Tenant Isolation (NON-NEGOTIABLE) | Non-null `tenant_id` on all tenant data; app-level `TenantContext` + forced RLS failing closed; tenant never taken from URL; cross-tenant → 404; dedicated isolation test suite for every endpoint × record type. Platform-level tables justified below. | ✅ | ✅ |
| II | Consent and Compliance First | No marketing sends in this feature. Data minimization: platform log stores email HMAC, not address; outbox payload encrypted and cleared after send. Erasure of users is an open clarification (research R23) — audit rows reference user IDs so anonymization is possible later. | ✅ | ✅ |
| III | API-First | OpenAPI 3.1 written in this phase ([contracts/openapi.yaml](./contracts/openapi.yaml)); `/api/v1`; web app uses only generated client of this contract; contract tests. | ✅ | ✅ |
| IV | Test-First (NON-NEGOTIABLE) | Tasks will order tests before implementation per story; unit, integration (real Postgres/Redis), isolation and permission suites; CI gate. | ✅ | ✅ |
| V | Reliable Asynchronous Processing | All email via transactional outbox → BullMQ worker; idempotent by outbox ID; retries with backoff; dead-letter state; cleanup jobs in worker. | ✅ | ✅ |
| VI | Security by Default | Permission Matrix guard on every route (build fails if a route lacks it); Argon2id; hashed one-time tokens; hashed session IDs; CSRF token + Origin check; zod validation at the boundary; TLS in transit, encrypted storage at rest (hosting); audit log for login, role change, deactivation, reset, transfer; secrets only from env (`.env` locally, secret manager deployed). | ✅ | ✅ |
| VII | Observability | pino JSON logs with correlation, tenant and user IDs; email/name masking; OpenTelemetry traces and metrics (logins, failures, locks, emails, outbox lag). | ✅ | ✅ |
| VIII | Simplicity and Incremental Delivery | Modular monolith; one `identity` module with a public service interface; plain pnpm scripts, no build orchestrator; stories deliverable in priority order. Extra process and package justified below. | ✅ | ✅ |
| IX | Original Product | Own UI design on unstyled Radix primitives; no third-party product names, logos or copied layouts. | ✅ | ✅ |
| — | WCAG 2.1 AA; externalized text; UTC storage | axe-core on every screen in E2E; react-i18next (web) and i18next (emails); `timestamptz` + IANA zones. | ✅ | ✅ |
| — | Sender-domain verification; template sanitization; per-tenant rate limits | Not applicable yet (no tenant-authored email in this feature); auth endpoints rate-limited per IP/email. | ✅ | ✅ |
| — | Workflow gates: review, CI, secret scanning, backward-compatible migrations | GitHub Actions with gitleaks, lint, type-check, all suites, `pnpm audit`; migrations additive-only after first release. | ✅ | ✅ |

**Result**: PASS (pre-research and post-design). Deviations requiring justification are listed in
Complexity Tracking.

## Project Structure

### Documentation (this feature)

```text
specs/001-tenant-user-management/
├── plan.md              # This file
├── research.md          # Phase 0: decisions R0–R24
├── data-model.md        # Phase 1: roles, tables, RLS, functions, state transitions
├── quickstart.md        # Phase 1: run locally + SC-001 walkthrough
├── contracts/
│   └── openapi.yaml     # Phase 1: OpenAPI 3.1 contract (/api/v1)
├── checklists/
│   └── requirements.md  # Spec quality checklist
└── tasks.md             # Phase 2 (/speckit-tasks — not created here)
```

### Source Code (repository root)

```text
apps/
├── api/                          # NestJS HTTP API
│   ├── src/
│   │   ├── main.ts
│   │   ├── app.module.ts
│   │   ├── platform/             # cross-cutting: config (zod env), logging, telemetry,
│   │   │                         #   correlation ID, problem-details filter, CSRF, rate limits
│   │   └── identity/             # feature module
│   │       ├── identity.module.ts
│   │       ├── public/           # ONLY exports other modules may import:
│   │       │                     #   IdentityService (current actor, tenant), guards, decorators
│   │       ├── auth/             # sign-up, verify, login/logout, reset, invitation accept
│   │       ├── auth-lookup/      # sole caller of identity_auth.* SECURITY DEFINER functions
│   │       ├── sessions/         # Redis session store, revoke-all
│   │       ├── authz/            # permission-matrix.ts, @Requires guard
│   │       ├── users/            # list, role change, deactivate/reactivate
│   │       ├── invitations/
│   │       ├── tenant/           # settings, ownership transfer
│   │       ├── profile/
│   │       ├── audit/            # writer (same transaction) + query
│   │       ├── passwords/        # Argon2id, policy, breach check, common list
│   │       ├── tokens/           # one-time link issue/redeem
│   │       └── outbox/           # enqueue (insert) side only
│   └── test/
│       ├── unit/
│       ├── integration/
│       ├── isolation/            # SC-002 suite
│       └── permissions/          # SC-003 suite
├── worker/                       # BullMQ worker process
│   ├── src/
│   │   ├── main.ts
│   │   ├── outbox-relay/         # SKIP LOCKED poller → BullMQ
│   │   ├── email/                # EmailProvider interface, SMTP provider, templates (i18next)
│   │   └── maintenance/          # expire invitations, purge sign-ups/links/audit (daily)
│   └── test/
└── web/                          # React SPA
    ├── src/
    │   ├── api/                  # openapi-fetch client from packages/contracts
    │   ├── locales/en/           # all user-facing text
    │   ├── routes/               # signup, verify, login, reset, accept-invite, workspace/*
    │   ├── components/           # Radix-based accessible components, own styling
    │   └── lib/                  # time-zone formatting, session handling
    └── e2e/                      # Playwright + axe-core

packages/
├── contracts/                    # openapi.yaml (source of truth) + generated TS types
├── db/                           # Drizzle schema, SQL migrations (incl. RLS, roles, functions),
│   │                             #   withTenant() helper
│   ├── scripts/setup-local.ts    # creates roles + identity_dev / identity_e2e on local PostgreSQL
│   └── test-support/             # global-setup (template DB), per-worker test DB, test Redis, fixtures
└── config/                       # shared tsconfig, ESLint (incl. import restrictions), Vitest presets,
                                  #   test-support/mailpit.ts

scripts/check-services.ts         # verifies local PostgreSQL 16, Redis ≥ 7 and Mailpit are reachable
.github/workflows/ci.yml          # gitleaks, lint, typecheck, unit, integration, e2e, audit
```

**Structure Decision**: pnpm workspaces monorepo with three apps (`api`, `worker`, `web`) and three
packages (`contracts`, `db`, `config`). The `identity` module exposes only `identity/public/` to
future modules (enforced by an ESLint import boundary rule). `packages/db` is shared by the API and
worker so both use the same schema and `withTenant()` helper.

## Complexity Tracking

| Violation / deviation | Why needed | Simpler alternative rejected because |
|-----------------------|------------|--------------------------------------|
| **Platform-level tables without `tenant_id`**: `pending_signups`, `platform_security_events`, and nullable `tenant_id` in `outbox_messages` (Principle I) | A sign-up exists before its tenant does; failed logins for unknown emails belong to no tenant (spec edge case); sign-up emails have no tenant. | Creating the tenant before verification would leave unverified "ghost" tenants and let anyone reserve tenants. Mitigations: `pending_signups` has RLS with no `app_api` policy (function access only); platform events store an email HMAC, not the address; `app_api` can only INSERT into the outbox, never read it. |
| **`SECURITY DEFINER` lookup functions** that read across tenants (Principle I) | Login, sign-up, reset and link redemption must find a record by email or token before the tenant is known. | A BYPASSRLS role for the API would remove the second isolation layer everywhere. The functions return minimal columns, are callable only from `auth-lookup/` (lint rule), and the app re-reads under RLS before acting. |
| **Redis session keys not tenant-prefixed** (Principle I, "every cache entry scoped to a tenant") | The cookie carries no tenant; the session lookup is what establishes the tenant. | Putting the tenant in the cookie adds nothing (it must still be verified server-side). The value carries `tenantId`; the user is reloaded under RLS every request. Rate-limit keys are per IP/email-HMAC by design (abuse spans tenants). |
| **Separate worker process** (`apps/worker`) (Principle VIII) | Principle V requires email and cleanup to run outside requests, with retries; isolating it keeps slow SMTP and cron work off API latency. | Running BullMQ processors inside the API process works for one instance but couples scaling and makes an API restart drop in-flight jobs. The worker shares `packages/db`; no duplicated logic. |
| **Third shared package** `packages/db` beyond `contracts` and `config` | Both `api` and `worker` need the schema, migrations and `withTenant()`. | Duplicating the schema in two apps risks drift in tenant-isolation code; importing the worker from the API breaks module boundaries. |
| **Per-account lockout enables deliberate lockout of a known user** (Principle VI trade-off) | Required by spec FR-010. | Mitigated by per-IP rate limits; alternative policies await the open clarification (research R10, R23). |

## Open Items Before `/speckit-tasks`

- Unanswered clarifications (research R23): email change, Owner recovery, user deletion/erasure,
  personal/disposable email domains, session timeout values, lockout policy. The plan implements
  the spec as written; answers may add or change tasks.
- Dev machine: Node.js 22 LTS, pnpm, PostgreSQL 16, Redis 7 (WSL2 or Memurai) and Mailpit are
  not installed yet (Node 26 is present). Docker is intentionally not used locally (research R24).
- Pending decisions (not in this feature): production email provider, cloud hosting / secret
  manager, licence of the common-password list.
