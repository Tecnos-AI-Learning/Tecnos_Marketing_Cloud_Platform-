<!--
Sync Impact Report
==================
Version change: (unversioned template) → 1.0.0
Bump rationale: Initial ratification; all placeholders replaced with concrete governance.

Modified principles (template placeholder → new title):
  - [PRINCIPLE_1_NAME] → I. Tenant Isolation (NON-NEGOTIABLE)
  - [PRINCIPLE_2_NAME] → II. Consent, Privacy & Deliverability Compliance (NON-NEGOTIABLE)
  - [PRINCIPLE_3_NAME] → III. Modular, API-First Domains
  - [PRINCIPLE_4_NAME] → IV. Test-First & Contract Testing
  - [PRINCIPLE_5_NAME] → V. Reliable, Idempotent Messaging at Scale
Added principles:
  - VI. Observability & Auditability
  - VII. Simplicity & Incremental Delivery
Added sections:
  - Platform Constraints & Security Requirements (was [SECTION_2_NAME])
  - Development Workflow & Quality Gates (was [SECTION_3_NAME])
Removed sections: none

Templates requiring updates (read at runtime, not modified by this command):
  - .specify/templates/plan-template.md: ✅ no change needed ("Constitution Check" gate reads this file)
  - .specify/templates/spec-template.md: ✅ no change needed
  - .specify/templates/tasks-template.md: ✅ no change needed

Follow-up TODOs:
  - TODO(PRODUCT_NAME): "Engage Cloud" is a working name; confirm final product name.
-->

# Engage Cloud Constitution

Engage Cloud is an original, multi-tenant marketing automation platform providing contact
management, audience segmentation, multi-channel messaging (email, SMS, push), customer journey
orchestration, content management, and campaign analytics, with capabilities comparable to
commercial marketing clouds. It MUST NOT use any third party's trademarks, logos, proprietary
code, or copyrighted UI assets.

## Core Principles

### I. Tenant Isolation (NON-NEGOTIABLE)

- Every persisted record (contacts, segments, journeys, sends, events, assets) MUST carry a
  tenant identifier, and every query MUST be scoped by it at the data-access layer, not only in
  application code paths.
- Cross-tenant reads or writes MUST be impossible through any public or internal API; automated
  tests MUST prove that a request authenticated for tenant A cannot see or mutate tenant B data.
- Per-tenant quotas and rate limits MUST prevent one tenant's workload from degrading others.

Rationale: The platform stores customer PII for many businesses; a single isolation failure is a
data breach.

### II. Consent, Privacy & Deliverability Compliance (NON-NEGOTIABLE)

- No message MAY be sent to a contact without a recorded, channel-specific consent status that
  permits it; suppression lists, unsubscribes, and bounces MUST be checked at send time.
- Every commercial email MUST include a working one-click unsubscribe and sender identification;
  unsubscribe requests MUST take effect before any subsequent send.
- The platform MUST support data-subject requests (access, export, erasure) and data-retention
  policies to satisfy GDPR, CAN-SPAM, CASL, and Japan's APPI.
- PII MUST be encrypted in transit (TLS 1.2+) and at rest, and MUST NOT appear in logs, metrics
  labels, or error messages.

Rationale: Sending without consent creates legal liability and destroys sender reputation for all
tenants sharing infrastructure.

### III. Modular, API-First Domains

- The platform is divided into bounded domains (Identity & Tenancy, Contacts & Data, Segmentation,
  Content, Messaging Channels, Journey Orchestration, Analytics). Each domain owns its data and
  MUST NOT read another domain's storage directly.
- Every user-facing capability MUST be exposed through a versioned, documented API (OpenAPI for
  REST, schema-registered contracts for events) before or alongside any UI for it.
- Breaking API or event-contract changes MUST use a new version and a published deprecation
  window; existing versions MUST keep working until that window ends.

Rationale: Marketers integrate the platform with CRMs, e-commerce, and data warehouses; stable
APIs are the product as much as the UI is.

### IV. Test-First & Contract Testing

- Tests MUST be written and observed failing before implementation (Red-Green-Refactor).
- Each domain MUST have unit tests for business rules and contract tests for every API endpoint
  and event schema it publishes or consumes.
- Integration tests are REQUIRED for: send pipelines, consent/suppression enforcement, journey
  state transitions, tenant isolation, and any cross-domain workflow.
- A change MUST NOT merge with failing tests or reduced coverage of the paths listed above.

Rationale: Bugs in sending or segmentation reach end customers' inboxes and cannot be recalled.

### V. Reliable, Idempotent Messaging at Scale

- Send, journey, and event-ingestion pipelines MUST be asynchronous and queue-based, with retries,
  backoff, and dead-letter handling.
- Every send MUST carry an idempotency key so that retries never deliver a duplicate message to
  the same contact for the same send.
- Journey execution MUST persist contact state durably so that a process restart resumes without
  skipping or repeating steps.
- Each feature plan MUST state measurable throughput and latency targets for its pipeline (for
  example, messages per minute and p95 API latency) and how they will be verified.

Rationale: Campaigns fan out to millions of recipients; duplicates and lost messages are visible,
costly failures.

### VI. Observability & Auditability

- All services MUST emit structured logs, metrics, and distributed traces carrying a correlation
  ID and tenant ID (never PII).
- Every send, bounce, open, click, unsubscribe, and consent change MUST be recorded as an
  immutable event usable for analytics and audit.
- Administrative and configuration changes (users, roles, journeys, sender domains) MUST be written
  to a tenant-visible audit log.

Rationale: Operators need to diagnose delivery issues quickly, and tenants need proof of
compliance.

### VII. Simplicity & Incremental Delivery

- Features MUST be delivered as independently shippable vertical slices; the first slice of any
  domain MUST be the smallest version that delivers user value.
- New infrastructure components, services, or dependencies MUST be justified in the plan's
  Complexity Tracking table; the simpler alternative and why it was rejected MUST be stated.
- YAGNI applies: no speculative abstractions, plug-in systems, or channels without a spec.

Rationale: The full product surface is very large; scope discipline is the main risk control.

## Platform Constraints & Security Requirements

- Authentication MUST use a standards-based protocol (OAuth 2.0 / OpenID Connect); API clients use
  scoped tokens. Authorization MUST be role-based per tenant, with least privilege by default.
- Secrets MUST be stored in a secret manager, never in source control or configuration files.
- Sender domains MUST be verified (SPF, DKIM, DMARC) before a tenant can send email from them.
- User-supplied content (templates, personalization scripts) MUST be sandboxed and sanitized to
  prevent script injection and server-side template injection.
- Accessibility: the web application MUST meet WCAG 2.1 AA.
- Internationalization: UI text and message content MUST support Unicode and multiple locales,
  including Japanese, from the first release.
- The technology stack is chosen per feature in `/speckit-plan` and MUST be consistent across
  domains unless a deviation is justified under Principle VII.

## Development Workflow & Quality Gates

- Work proceeds through Spec Kit: `/speckit-specify` → `/speckit-clarify` (as needed) →
  `/speckit-plan` → `/speckit-tasks` → `/speckit-implement`.
- Every plan MUST pass the Constitution Check against Principles I–VII before research and again
  after design; violations MUST be recorded and justified or the plan revised.
- Every change MUST be reviewed by at least one other contributor, who verifies tenant scoping,
  consent enforcement, PII handling, and test coverage.
- CI MUST run linting, unit, contract, and integration tests, plus dependency vulnerability
  scanning; any high-severity finding blocks merge.
- Database schema changes MUST be backward-compatible migrations that allow zero-downtime deploys.

## Governance

- This constitution supersedes all other practices and guidelines in this repository. Where a
  spec, plan, or task conflicts with it, the constitution wins until it is amended.
- Amendments require a written proposal stating the change and its rationale, review by the
  project maintainers, and a migration plan for any affected in-flight specs or code.
- Versioning follows semantic versioning: MAJOR for removing or redefining a principle, MINOR for
  adding a principle or section or materially expanding guidance, PATCH for clarifications and
  wording fixes.
- Compliance is checked at every plan's Constitution Check gate and in every code review; any
  justified exception MUST be documented in the plan's Complexity Tracking table.
- Runtime development guidance for agents lives in the project's agent guidance file (for example
  `CLAUDE.md`) and MUST NOT contradict this constitution.

**Version**: 1.0.0 | **Ratified**: 2026-12-18 | **Last Amended**: 2026-12-18
