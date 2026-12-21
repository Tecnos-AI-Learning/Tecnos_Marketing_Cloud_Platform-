# Data Model: Tenant and User Management (001)

**Date**: 2026-12-21 | **Plan**: [plan.md](./plan.md) | **Research**: [research.md](./research.md)

PostgreSQL 16. All timestamps `timestamptz` (UTC). Primary keys are UUID v7 (time-ordered,
generated in the application) unless noted. Schema `identity` holds the tables; `identity_auth`
and `identity_maint` hold `SECURITY DEFINER` functions.

## 1. Database roles

| Role           | Login | Owns tables | RLS               | Purpose |
|----------------|-------|-------------|-------------------|---------|
| `app_migrator` | yes   | yes         | n/a (owner)       | Runs migrations; owns `SECURITY DEFINER` functions. Never used by running services. |
| `app_api`      | yes   | no          | enforced          | The API. `NOSUPERUSER NOBYPASSRLS`. |
| `app_worker`   | yes   | no          | enforced          | The worker. Privileges only on `outbox_messages` and `EXECUTE` on `identity_maint.*`. |

All tenant-owned tables use `ENABLE ROW LEVEL SECURITY` **and** `FORCE ROW LEVEL SECURITY`.

## 2. Tenant context and the standard RLS policy

Every API transaction starts with:

```sql
select set_config('app.tenant_id', $1, true);  -- true = local to this transaction
```

Standard policy applied to each tenant-owned table `T` (shown once):

```sql
create policy tenant_isolation on identity.T
  for all to app_api
  using      (tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid)
  with check (tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid);
```

If `app.tenant_id` is not set, the comparison is NULL → zero rows readable or writable (fail
closed). `tenants` uses the same policy on `id` instead of `tenant_id`.

## 3. Tables

### 3.1 `tenants` — tenant-owned (policy on `id`)

| Column              | Type        | Null | Notes |
|---------------------|-------------|------|-------|
| `id`                | uuid        | no   | PK |
| `name`              | text        | no   | 1–200 chars after trim; not unique |
| `default_time_zone` | text        | no   | IANA name |
| `status`            | text        | no   | `active` (only value in this feature; reserved for suspension later) |
| `created_at`        | timestamptz | no   | default `now()` |
| `updated_at`        | timestamptz | no   | default `now()` |

Checks: `char_length(btrim(name)) between 1 and 200`, `status in ('active')`.
Grants (`app_api`): `SELECT, INSERT, UPDATE`. No `DELETE` (tenant deletion out of scope).

### 3.2 `users` — tenant-owned

| Column                           | Type        | Null | Notes |
|----------------------------------|-------------|------|-------|
| `id`                             | uuid        | no   | PK |
| `tenant_id`                      | uuid        | no   | FK → `tenants.id` |
| `email`                          | text        | no   | As entered (trimmed), for display |
| `email_normalized`               | text        | no   | trim + NFC + lowercase |
| `name`                           | text        | no   | 1–200 chars |
| `role`                           | text        | no   | `owner` \| `admin` \| `marketer` \| `analyst` |
| `status`                         | text        | no   | `active` \| `deactivated` |
| `time_zone`                      | text        | no   | IANA name |
| `password_hash`                  | text        | no   | Argon2id encoded hash |
| `email_verified_at`              | timestamptz | no   | Set from sign-up verification or invitation acceptance |
| `password_changed_at`            | timestamptz | no   | |
| `last_login_at`                  | timestamptz | yes  | |
| `failed_login_count`             | int         | no   | default 0 |
| `failed_login_window_started_at` | timestamptz | yes  | Start of current 15-min window |
| `locked_until`                   | timestamptz | yes  | Login refused while `> now()` |
| `deactivated_at`                 | timestamptz | yes  | |
| `created_at`, `updated_at`       | timestamptz | no   | |

Indexes and constraints:
- `users_email_normalized_key` UNIQUE (`email_normalized`) — **platform-wide** (FR-004). Uniqueness is
  enforced regardless of RLS.
- `users_one_owner_per_tenant` UNIQUE (`tenant_id`) WHERE `role = 'owner'` — at most one Owner.
- `users_tenant_status_idx` (`tenant_id`, `status`, `name`) — user list.
- CHECK `email_normalized = lower(btrim(email_normalized))`.
- CHECK `role in ('owner','admin','marketer','analyst')`, `status in ('active','deactivated')`.
- CHECK `not (role = 'owner' and status = 'deactivated')` — Owner cannot be deactivated.
- CHECK `(status = 'deactivated') = (deactivated_at is not null)`.
- Constraint trigger `users_exactly_one_owner` `DEFERRABLE INITIALLY DEFERRED`, `AFTER INSERT OR
  UPDATE OF role OR DELETE`: at commit, raises unless each affected tenant has exactly one Owner.
Grants (`app_api`): `SELECT, INSERT, UPDATE`. No `DELETE`.

### 3.3 `invitations` — tenant-owned

| Column                 | Type        | Null | Notes |
|------------------------|-------------|------|-------|
| `id`                   | uuid        | no   | PK |
| `tenant_id`            | uuid        | no   | FK → `tenants.id` |
| `email`                | text        | no   | As entered (trimmed) |
| `email_normalized`     | text        | no   | |
| `role`                 | text        | no   | `admin` \| `marketer` \| `analyst` (never `owner`) |
| `status`               | text        | no   | `pending` \| `accepted` \| `revoked` \| `expired` |
| `invited_by_user_id`   | uuid        | no   | FK → `users.id` |
| `last_sent_at`         | timestamptz | no   | |
| `expires_at`           | timestamptz | no   | `last_sent_at + 7 days` |
| `accepted_at`          | timestamptz | yes  | |
| `accepted_user_id`     | uuid        | yes  | FK → `users.id` |
| `revoked_at`           | timestamptz | yes  | |
| `revoked_by_user_id`   | uuid        | yes  | FK → `users.id` |
| `created_at`, `updated_at` | timestamptz | no |  |

Indexes and constraints:
- `invitations_one_pending_per_email` UNIQUE (`tenant_id`, `email_normalized`) WHERE `status = 'pending'`.
- `invitations_tenant_status_idx` (`tenant_id`, `status`, `created_at desc`).
- CHECK `role in ('admin','marketer','analyst')`; CHECK on `status` values.
- CHECK `(status = 'accepted') = (accepted_at is not null and accepted_user_id is not null)`.
- CHECK `(status = 'revoked') = (revoked_at is not null)`.
A `pending` row whose `expires_at <= now()` is treated as expired by every read; the daily
maintenance job flips it to `expired`.
Grants (`app_api`): `SELECT, INSERT, UPDATE`.

### 3.4 `one_time_links` — tenant-owned (invitation and password-reset links)

| Column           | Type        | Null | Notes |
|------------------|-------------|------|-------|
| `id`             | uuid        | no   | PK |
| `tenant_id`      | uuid        | no   | FK → `tenants.id` |
| `purpose`        | text        | no   | `invitation` \| `password_reset` |
| `user_id`        | uuid        | yes  | Required for `password_reset` |
| `invitation_id`  | uuid        | yes  | Required for `invitation` |
| `token_hash`     | bytea       | no   | SHA-256 of the token (32 bytes) |
| `expires_at`     | timestamptz | no   | invitation: 7 days; reset: 1 hour |
| `used_at`        | timestamptz | yes  | |
| `invalidated_at` | timestamptz | yes  | Superseded by a newer link, or invitation revoked |
| `created_at`     | timestamptz | no   | |

Indexes and constraints:
- `one_time_links_token_hash_key` UNIQUE (`token_hash`).
- `one_time_links_active_reset_idx` (`user_id`) WHERE `purpose = 'password_reset' and used_at is null and invalidated_at is null`.
- `one_time_links_active_invite_idx` (`invitation_id`) WHERE `purpose = 'invitation' and used_at is null and invalidated_at is null`.
- CHECK `(purpose = 'password_reset') = (user_id is not null)`;
  CHECK `(purpose = 'invitation') = (invitation_id is not null)`.
- CHECK `octet_length(token_hash) = 32`.
Grants (`app_api`): `SELECT, INSERT, UPDATE`. Rows older than 30 days are purged by maintenance.

### 3.5 `audit_events` — tenant-owned, append-only

| Column           | Type        | Null | Notes |
|------------------|-------------|------|-------|
| `id`             | uuid        | no   | PK (v7) |
| `tenant_id`      | uuid        | no   | FK → `tenants.id` |
| `occurred_at`    | timestamptz | no   | default `now()` |
| `actor_type`     | text        | no   | `user` \| `system` \| `anonymous` (e.g. failed login for a known email) |
| `actor_user_id`  | uuid        | yes  | FK → `users.id` |
| `action`         | text        | no   | See list below |
| `target_type`    | text        | yes  | `user` \| `invitation` \| `tenant` |
| `target_id`      | uuid        | yes  | |
| `outcome`        | text        | no   | `success` \| `failure` |
| `ip`             | inet        | yes  | |
| `user_agent`     | text        | yes  | ≤ 256 chars |
| `correlation_id` | text        | no   | |
| `metadata`       | jsonb       | no   | default `{}`; e.g. `{ "fromRole": "marketer", "toRole": "analyst" }`, `{ "email": "…" }` for invitations. Never passwords, hashes, tokens or session IDs. |

Actions: `tenant.created`, `user.email_verified`, `auth.login`, `auth.login_failed`, `auth.logout`,
`auth.locked`, `invitation.sent`, `invitation.resent`, `invitation.revoked`, `invitation.accepted`,
`user.role_changed`, `user.deactivated`, `user.reactivated`, `password.reset_requested`,
`password.reset_completed`, `password.changed`, `profile.updated`, `tenant.updated`,
`ownership.transferred`.

Indexes: (`tenant_id`, `occurred_at desc`, `id desc`); (`tenant_id`, `action`, `occurred_at desc`);
(`tenant_id`, `actor_user_id`, `occurred_at desc`).
Grants (`app_api`): `SELECT, INSERT` only. Trigger `audit_events_immutable` raises on `UPDATE` or
`DELETE` unless `current_setting('app.audit_purge', true) = 'on'` (set only inside
`identity_maint.purge_audit_events`). Retention ≥ 1 year.

### 3.6 `pending_signups` — platform-level (no tenant yet; see Complexity Tracking)

| Column              | Type        | Null | Notes |
|---------------------|-------------|------|-------|
| `id`                | uuid        | no   | PK; also becomes the new tenant's ID on verification |
| `email`             | text        | no   | |
| `email_normalized`  | text        | no   | |
| `company_name`      | text        | no   | |
| `name`              | text        | no   | |
| `time_zone`         | text        | no   | From browser |
| `password_hash`     | text        | no   | Argon2id |
| `token_hash`        | bytea       | no   | SHA-256 of verification token |
| `token_expires_at`  | timestamptz | no   | `+24 hours` |
| `expires_at`        | timestamptz | no   | `created_at + 7 days` — row discarded after |
| `created_at`        | timestamptz | no   | |

Indexes: UNIQUE (`email_normalized`); UNIQUE (`token_hash`); (`expires_at`).
RLS enabled with **no policy for `app_api`** (deny all); all access goes through
`identity_auth.*` functions. Re-submitting sign-up for the same email replaces the row's token and
details (new 24 h token; `expires_at` unchanged).

### 3.7 `platform_security_events` — platform-level

| Column           | Type        | Null | Notes |
|------------------|-------------|------|-------|
| `id`             | uuid        | no   | PK |
| `occurred_at`    | timestamptz | no   | |
| `action`         | text        | no   | `auth.login_failed_unknown_email`, `auth.rate_limited`, `signup.existing_email` |
| `email_hmac`     | bytea       | yes  | HMAC-SHA-256(`PLATFORM_HMAC_KEY`, normalized email); never the address |
| `ip`             | inet        | yes  | |
| `correlation_id` | text        | no   | |

Grants (`app_api`): `INSERT` only. Not visible to any tenant. Retention 1 year.

### 3.8 `outbox_messages` — platform-level queue (see Complexity Tracking)

| Column            | Type        | Null | Notes |
|-------------------|-------------|------|-------|
| `id`              | uuid        | no   | PK; BullMQ `jobId` and email idempotency key |
| `tenant_id`       | uuid        | yes  | Null only for sign-up emails (no tenant yet) |
| `kind`            | text        | no   | `signup_verification`, `signup_existing_account_notice`, `invitation`, `password_reset` |
| `locale`          | text        | no   | `en` for now |
| `payload`         | bytea       | yes  | AES-256-GCM ciphertext (recipient, names, link URL). NULL after `sent`/`dead`. |
| `status`          | text        | no   | `pending` \| `queued` \| `sent` \| `dead` |
| `attempts`        | int         | no   | default 0 |
| `last_error_code` | text        | yes  | Provider error code only; no message bodies |
| `created_at`      | timestamptz | no   | |
| `sent_at`         | timestamptz | yes  | |

Index: (`status`, `created_at`) WHERE `status in ('pending','queued')`.
Grants: `app_api` → `INSERT` only (cannot read other tenants' messages); `app_worker` →
`SELECT, UPDATE`. Rows older than 30 days in `sent`/`dead` are purged.

## 4. `SECURITY DEFINER` functions

All owned by `app_migrator`, `SET search_path = identity, pg_temp`, `EXECUTE` granted only to the
role listed. Each returns the minimum columns needed.

| Function | Granted to | Purpose |
|----------|-----------|---------|
| `identity_auth.find_login_candidate(email_normalized text)` | app_api | Login: user id, tenant id, password hash, status, verified, lock fields |
| `identity_auth.email_in_use(email_normalized text)` | app_api | True if a user or live pending sign-up has the email |
| `identity_auth.upsert_pending_signup(...)` | app_api | Create/replace a pending sign-up |
| `identity_auth.take_pending_signup(token_hash bytea)` | app_api | Atomically fetch + delete a valid pending sign-up for verification |
| `identity_auth.find_link(token_hash bytea, purpose text)` | app_api | Link id + tenant id for an active link |
| `identity_maint.expire_invitations()` | app_worker | Flip overdue `pending` → `expired`; invalidate their links |
| `identity_maint.purge_expired_signups()` | app_worker | Delete pending sign-ups past `expires_at` |
| `identity_maint.purge_old_links()` | app_worker | Delete links older than 30 days |
| `identity_maint.purge_audit_events(retention interval)` | app_worker | Delete audit and platform events older than retention (min 1 year) |

## 5. Redis keys (not persistent data)

| Key | Value | TTL |
|-----|-------|-----|
| `sess:{sha256(sid)}` | hash `{userId, tenantId, createdAt, lastSeenAt, csrfToken}` | `min(30 min, createdAt + 12 h − now)`, refreshed per request |
| `user-sessions:{userId}` | set of session hashes | 12 h, refreshed |
| `login-fail:{emailHmac}` | counter for **unknown** emails (R9) | 15 min |
| `rl:{route}:{ip}` / `rl:{route}:{emailHmac}` | rate-limit counters | per limit window |
| `bull:*` | BullMQ queues (`email`, `maintenance`) | managed by BullMQ |

Session keys are not tenant-prefixed because the session is what establishes the tenant; the value
carries `tenantId`, and the user row is reloaded under RLS on each request.

## 6. State transitions

### Pending sign-up
```
(none) --submit--> PENDING --verify (valid token, ≤24h)--> [deleted] + Tenant + Owner user created
PENDING --resubmit / resend--> PENDING (new token, old token invalid)
PENDING --7 days elapse--> [purged]
```
Verification fails (no state change) if the token is expired/unknown, or if the email became a
registered user in the meantime (e.g. accepted an invitation) — the person is told to log in.

### Invitation
```
(none) --invite--> PENDING --accept (valid link)--> ACCEPTED (user created, email verified)
PENDING --resend--> PENDING (new link, expires_at = now + 7d, old link invalidated)
PENDING --revoke--> REVOKED (link invalidated)
PENDING --expires_at passes--> EXPIRED
```
ACCEPTED, REVOKED, EXPIRED are terminal. Inviting the same email again while PENDING resends
instead of creating a new row.

### User
```
(created) --> ACTIVE <--deactivate / reactivate--> DEACTIVATED   (not allowed for role=owner)
Role: owner <--transfer--> admin; admin/marketer/analyst changes per Permission Matrix
Lock (independent of status):
UNLOCKED --5th failure within 15 min--> LOCKED (locked_until = now + 15m)
LOCKED --locked_until passes | password reset--> UNLOCKED (counters reset)
UNLOCKED --successful login--> UNLOCKED (counters reset)
```
Deactivation and password reset/change delete all of the user's sessions in the same request.

### One-time link
```
ACTIVE --redeem (before expires_at)--> USED
ACTIVE --newer link issued | invitation revoked--> INVALIDATED
ACTIVE --expires_at passes--> EXPIRED (derived; no write)
```
Only ACTIVE links can be redeemed; redemption is a single conditional `UPDATE … RETURNING`.

### Outbox message
```
PENDING --relay--> QUEUED --send ok--> SENT (payload nulled)
QUEUED --send failed, attempts < 8--> QUEUED (retry with backoff)
QUEUED --8 failures--> DEAD (payload nulled, alert metric)
```

## 7. Validation rules (from the spec)

| Field | Rule |
|-------|------|
| Email | trimmed, ≤ 254 chars, one `@`, valid per HTML email input syntax; compared normalized |
| Password | 12–128 chars; not in common list; not in breached check (fail open to list) |
| Company name, user name | trimmed, 1–200 chars |
| Time zone | valid IANA name |
| Invitation role | `admin` (Owner only), `marketer`, `analyst` |
| Role change target | per Permission Matrix; never to/from `owner` (transfer only) |
