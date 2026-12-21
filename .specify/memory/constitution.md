<!--
Sync Impact Report
==================
Version change: 1.0.0 → 1.1.0 (2026-12-21)
Bump rationale: MINOR — materially expanded secrets-handling guidance.
Modified principles:
  - VI. Security by Default: credentials only via environment variables (.env locally, secret
    manager when deployed); never hard-coded, logged or placed in specs/tests/commits.
Modified sections:
  - Additional Constraints: secret-manager rule split into local .env / deployed secret manager;
    .env.example required.
  - Development Workflow & Quality Gates: mandatory secret scanning; leaked credentials rotated.
Removed sections: none
Templates: ✅ no changes needed.

Previous report (1.0.0)
-----------------------
Version change: 1.0.0 (draft of 2026-12-18) → 1.0.0 (re-baselined 2026-12-21)
Bump rationale: The principle set was replaced and redefined, which would normally be a MAJOR
bump (2.0.0). The project owner explicitly requested version 1.0.0; no specs, plans or code
depend on the earlier draft yet, so this is treated as a re-ratification of the first version.

Modified principles (old → new):
  - I. Tenant Isolation (NON-NEGOTIABLE) → I. Tenant Isolation (NON-NEGOTIABLE) (redefined:
    files, caches, jobs and log lines now explicitly in scope)
  - II. Consent, Privacy & Deliverability Compliance → II. Consent and Compliance First
    (adds consent audit trail; encryption moved to VI; CASL dropped from named laws)
  - III. Modular, API-First Domains → III. API-First (UI uses the public API; contracts written
    during planning; module boundaries moved to VIII)
  - IV. Test-First & Contract Testing → IV. Test-First (NON-NEGOTIABLE)
  - V. Reliable, Idempotent Messaging at Scale → V. Reliable Asynchronous Processing
  - VI. Observability & Auditability → VII. Observability (audit log moved to VI)
  - VII. Simplicity & Incremental Delivery → VIII. Simplicity and Incremental Delivery
Added principles:
  - VI. Security by Default
  - IX. Original Product
Added sections:
  - Additional Constraints (replaces Platform Constraints & Security Requirements)
Removed sections: none (Development Workflow & Quality Gates retained)
Removed content:
  - Working product name "Engage Cloud" and the SMS/push channel scope
  - "Japanese from the first release" (now: text externalized so Japanese can be added later)
  - Mandatory per-plan throughput/latency targets and distributed tracing

Templates requiring updates (read at runtime, not modified by this command):
  - .specify/templates/plan-template.md: ✅ no change needed ("Constitution Check" gate and
    "Complexity Tracking" section already exist)
  - .specify/templates/spec-template.md: ✅ no change needed
  - .specify/templates/tasks-template.md: ✅ no change needed

Follow-up TODOs:
  - TODO(PRODUCT_NAME): final product name not yet chosen; it must comply with Principle IX.
-->

# Marketing Automation Platform Constitution

This constitution governs an original, multi-tenant B2B SaaS marketing automation platform
covering email campaigns, contact management, segmentation, journeys and analytics.

## Core Principles

### I. Tenant Isolation (NON-NEGOTIABLE)

- Every piece of customer data MUST belong to exactly one tenant.
- Every read, write, query, background job, file, cache entry and log line MUST be scoped to a
  tenant.
- Cross-tenant access is a critical defect and MUST be treated with the highest severity.
- Every feature MUST include automated tests proving that one tenant cannot see or modify another
  tenant's data.

Rationale: The platform holds many businesses' customer data; one isolation failure is a breach.

### II. Consent and Compliance First

- The platform MUST NOT send a marketing message to a contact without a recorded lawful basis or
  consent.
- Unsubscribes and hard bounces MUST suppress future sends immediately, taking effect before the
  next send starts.
- Every commercial email MUST include a working unsubscribe mechanism and sender identification.
- Every consent change MUST be recorded with its time, source and actor.
- The design MUST support GDPR, CAN-SPAM and Japan's APPI; exporting and deleting a contact's data
  on request MUST be possible.

Rationale: Sending without consent creates legal liability and damages sender reputation for every
tenant sharing the infrastructure.

### III. API-First

- Every capability MUST be available through a documented, versioned API before or at the same
  time as the UI.
- The UI MUST use the same public API as third-party integrations; no private UI-only endpoints.
- API contracts MUST be written during planning, before implementation begins.

Rationale: Customers integrate the platform with their own systems; a stable API is part of the
product, and sharing it with the UI keeps it complete and tested.

### IV. Test-First (NON-NEGOTIABLE)

- Tests MUST be written from the spec's acceptance criteria before implementation code, and MUST
  be observed failing first.
- Each feature MUST have unit tests for business rules, integration tests for API contracts and
  data access, and tenant-isolation tests.
- Code is not done until its tests pass in CI.

Rationale: Mistakes in sending or segmentation reach real inboxes and cannot be recalled.

### V. Reliable Asynchronous Processing

- Long-running or high-volume work (imports, sends, segment calculation, tracking ingest) MUST run
  as background jobs, never inside a user request.
- Jobs MUST be idempotent, retry-safe and resumable.
- Re-running a send MUST NOT email the same contact twice.

Rationale: Campaigns fan out to large audiences; duplicates and lost work are visible, costly
failures.

### VI. Security by Default

- Every action MUST be protected by least-privilege, role-based access control.
- Passwords and secrets MUST NOT be stored or logged in plain text.
- API keys, passwords, tokens and other credentials MUST be read only from environment variables.
  Locally they live in `.env`, which MUST NOT be committed; deployed environments inject them from
  a secret manager. Credentials MUST NOT be hard-coded, logged, returned in API responses, or
  included in error messages, specs, plans, tests or commit messages.
- All input MUST be validated at the API boundary.
- Personal data MUST be encrypted in transit and at rest.
- Security-relevant actions (login, role change, export, deletion) MUST be written to an audit log.

Rationale: The platform stores personal data on behalf of customers, who rely on it to meet their
own legal obligations.

### VII. Observability

- Every request and job MUST carry a correlation ID and a tenant ID in structured logs.
- Key operations MUST emit metrics for counts, durations and failures.
- Personal data (such as email addresses and names) MUST be masked in logs.

Rationale: Operators must be able to diagnose a problem for one tenant without exposing personal
data.

### VIII. Simplicity and Incremental Delivery

- Build the simplest design that satisfies the current spec.
- The system MUST start as a modular monolith with clear module boundaries; a module MAY be split
  into a separate service only when a measured need is documented.
- Each feature MUST deliver independently usable, testable value.
- No speculative features outside the current spec.

Rationale: The full product surface is large; scope discipline is the main control on risk and
cost.

### IX. Original Product

- This is an original product. It MUST NOT copy third-party product names, logos, UI designs or
  proprietary content.

Rationale: Protects the product and its owners from intellectual-property claims and keeps its
identity distinct.

## Additional Constraints

- Accessibility: the user interface MUST meet WCAG 2.1 AA.
- Language: the UI is in English, and all user-facing text MUST be externalized (no hard-coded
  strings) so that Japanese can be added later without code changes.
- Time: all timestamps MUST be stored in UTC and displayed in the user's time zone.
- Secrets: local development uses a git-ignored `.env`; staging and production use a secret
  manager. Secrets MUST NOT appear in source control or committed configuration files.
  `.env.example` MUST list every required variable with empty values.
- Sender domains MUST be verified (SPF, DKIM, DMARC) before a tenant can send email from them.
- User-supplied content such as email templates MUST be sanitized to prevent script and template
  injection.
- Per-tenant rate limits MUST prevent one tenant's workload from degrading service for others.

## Development Workflow & Quality Gates

- Work proceeds through Spec Kit: `/speckit-specify` → `/speckit-clarify` (as needed) →
  `/speckit-plan` → `/speckit-tasks` → `/speckit-implement`.
- Every plan MUST pass the Constitution Check against Principles I–IX before research and again
  after design.
- Every change MUST be reviewed by at least one other contributor, who checks tenant scoping,
  consent enforcement, personal-data handling and test coverage.
- CI MUST run linting and all required tests; a failing test blocks merge.
- Every commit MUST pass secret scanning (Gitleaks pre-commit hook now; a CI scan once CI exists).
  A leaked credential MUST be rotated immediately, not only removed from history.
- Database schema changes MUST be backward-compatible migrations.

## Governance

- This constitution overrides all other guidance in this repository. Where a spec, plan or task
  conflicts with it, the constitution wins until it is amended.
- Every plan MUST include a Constitution Check. Any violation MUST be justified in the plan's
  Complexity Tracking section, including the simpler alternative and why it was rejected.
- Amendments MUST include a documented reason and a semantic version bump: MAJOR for removing or
  redefining a principle, MINOR for adding a principle or section or materially expanding
  guidance, PATCH for clarifications and wording fixes.
- Compliance is checked at every plan's Constitution Check and in every code review.
- Runtime guidance for agents (for example `CLAUDE.md`) MUST NOT contradict this constitution.

**Version**: 1.1.0 | **Ratified**: 2026-12-21 | **Last Amended**: 2026-12-21
