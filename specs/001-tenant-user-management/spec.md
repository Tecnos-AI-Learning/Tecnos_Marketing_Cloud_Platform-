# Feature Specification: Tenant and User Management

**Feature Branch**: `001-tenant-user-management`

**Created**: 2026-12-21

**Status**: Draft

**Input**: User description: "Tenant and user management: the foundation of the platform. Every
other feature (contacts, campaigns, journeys) needs to know which company owns the data and which
person is acting, with what permissions. Sign-up with email verification, log in/out with lockout,
tenant isolation, invitations, user management, password reset, profile, ownership transfer and a
security audit log, with Owner / Admin / Marketer / Analyst roles."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign up a new company (Priority: P1)

A person whose company is new to the platform enters the company name, their own name, their work
email and a password. They receive an email with a verification link. Until they click it they
cannot use the account. Once verified, a new tenant exists for the company and they are its Owner.

**Why this priority**: Without sign-up no tenant or user can exist; it is the entry point to the
whole product.

**Independent Test**: Sign up with a fresh email, follow the verification link, and confirm a new
tenant exists with that person as its only user and Owner.

**Acceptance Scenarios**:

1. **Given** an email not registered on the platform, **When** the person submits company name,
   name, email and a valid password, **Then** they see a "check your email" message and receive a
   verification link.
2. **Given** a submitted but unverified sign-up, **When** the person tries to log in, **Then** they
   are told to verify their email first and can request a new verification link.
3. **Given** a valid, unused verification link, **When** the person opens it, **Then** the tenant
   is created, they become its Owner, and they land in the new tenant's workspace.
4. **Given** a password shorter than 12 characters or on the common/breached list, **When** the
   person submits the form, **Then** sign-up is refused with a message explaining the password
   rule.
5. **Given** an email already registered (in any letter case), **When** someone submits sign-up
   with it, **Then** they see the same "check your email" message as a new sign-up, no second
   account is created, and the existing account holder receives an email saying someone tried to
   sign up with their address.

---

### User Story 2 - Log in and out (Priority: P1)

A verified, active user logs in with email and password and lands in their tenant's workspace.
They can log out. Repeated failed attempts temporarily lock the account, and idle sessions expire.

**Why this priority**: Every other capability depends on knowing who is acting.

**Independent Test**: Log in with valid credentials, confirm the workspace loads; log out and
confirm protected pages are no longer reachable; make 5 wrong attempts and confirm the lock.

**Acceptance Scenarios**:

1. **Given** a verified, active user, **When** they enter the correct email (any letter case) and
   password, **Then** they are signed in and see their tenant's workspace.
2. **Given** a signed-in user, **When** they log out, **Then** their session ends and any further
   request with it is treated as signed-out.
3. **Given** a wrong email or wrong password, **When** a user attempts to log in, **Then** they see
   the same generic "email or password is incorrect" message in both cases.
4. **Given** 5 failed attempts for one account within 15 minutes, **When** any further attempt is
   made, **Then** the account is locked for 15 minutes; during the lock even the correct password
   is refused, with a message that the account is temporarily locked.
5. **Given** a signed-in user who has been inactive longer than the idle timeout, **When** they
   make their next request, **Then** they are asked to log in again.

---

### User Story 3 - Tenant isolation (Priority: P1)

A user only ever sees and acts on their own tenant's data, even if they guess or obtain another
tenant's identifiers or URLs.

**Why this priority**: Constitution Principle I (non-negotiable). A cross-tenant leak is a breach.

**Independent Test**: Create two tenants; as a user of tenant A, attempt to read, list, change and
delete every type of tenant B record this feature manages (users, invitations, audit entries,
tenant settings) by direct identifier and URL. Every attempt must fail.

**Acceptance Scenarios**:

1. **Given** a user of tenant A and a user ID belonging to tenant B, **When** the tenant A user
   requests that user's details, **Then** the platform responds exactly as if the record did not
   exist.
2. **Given** a user of tenant A, **When** they try to change the role of, deactivate, or resend an
   invitation belonging to tenant B, **Then** the action fails as "not found" and nothing changes.
3. **Given** any list (users, invitations, audit log), **When** a tenant A user views it, **Then**
   it contains only tenant A records.

---

### User Story 4 - Invite users (Priority: P2)

An Owner or Admin invites a person by email and chooses their role. The invitee receives a link
valid for 7 days, sets their name and password, and joins the tenant. Pending invitations can be
resent or revoked.

**Why this priority**: Teams need more than one person, but a single Owner can already use the
product.

**Independent Test**: As an Owner, invite a new email as Marketer, accept the invitation from the
email link, and confirm the new user can log in with the Marketer role.

**Acceptance Scenarios**:

1. **Given** an Owner or Admin, **When** they invite an unregistered email with an allowed role,
   **Then** a pending invitation is created and an email with a link valid for 7 days is sent.
2. **Given** a valid invitation link, **When** the invitee sets their name and a valid password,
   **Then** they join the tenant with the chosen role, their email counts as verified, and they are
   signed in.
3. **Given** an email that is already a member of this tenant, **When** an Owner or Admin invites
   it, **Then** the invitation is rejected with "This person is already a member of your
   workspace."
4. **Given** an email registered to a different tenant, **When** it is invited, **Then** the
   invitation is rejected with a generic "This email address can't be invited" message that does
   not name or reveal the other tenant.
5. **Given** a pending invitation, **When** an Owner or Admin resends it, **Then** a new link is
   emailed, the 7-day validity restarts, and any earlier link for it stops working.
6. **Given** a pending invitation, **When** it is revoked, **Then** its link no longer works.
7. **Given** an expired, revoked or already-used invitation link, **When** it is opened, **Then**
   the invitee sees that the invitation is no longer valid and is asked to contact their admin.
8. **Given** an email with a pending invitation, **When** someone invites it again, **Then** the
   existing invitation is resent instead of creating a duplicate.

---

### User Story 5 - Manage users (Priority: P2)

Owners and Admins see the tenant's user list, change roles, and deactivate or reactivate users,
within the limits of their own role.

**Why this priority**: Needed to control access once a team exists.

**Independent Test**: As an Owner, change a Marketer to Analyst, deactivate them, confirm they are
signed out and cannot log in, then reactivate them and confirm they can log in again.

**Acceptance Scenarios**:

1. **Given** an Owner or Admin, **When** they open the user list, **Then** they see each user's
   name, email, role, status (active, deactivated) and last login, plus pending invitations.
2. **Given** an Owner, **When** they change any non-Owner user's role, **Then** the new role takes
   effect on that user's next action.
3. **Given** an Admin, **When** they try to change the role of the Owner or of another Admin, or to
   make anyone an Admin, **Then** the action is refused.
4. **Given** a signed-in user, **When** an Owner or Admin deactivates them, **Then** all their
   sessions end immediately and they cannot log in until reactivated.
5. **Given** the Owner, **When** anyone tries to deactivate them or change their role, **Then** the
   action is refused (ownership changes only through transfer).
6. **Given** a deactivated user, **When** an Owner or Admin (within their limits) reactivates them,
   **Then** they can log in again with their existing password.

---

### User Story 6 - Password reset (Priority: P2)

A user who forgot their password requests a reset link by email. The link is valid for 1 hour and
works once. The response never reveals whether the email is registered.

**Why this priority**: Without it, a forgotten password locks a user out permanently.

**Independent Test**: Request a reset for a registered email, use the link to set a new password,
log in with it, and confirm the old password and the used link no longer work.

**Acceptance Scenarios**:

1. **Given** any email address, **When** a reset is requested, **Then** the same "if an account
   exists, we've sent a link" message is shown whether or not the email is registered.
2. **Given** a registered, active user, **When** they request a reset, **Then** they receive a link
   valid for 1 hour.
3. **Given** a valid reset link, **When** the user sets a new valid password, **Then** the password
   changes, the link stops working, all their other sessions end, and any login lock is cleared.
4. **Given** a reset link older than 1 hour or already used, **When** it is opened, **Then** the
   user is told it has expired and can request a new one.
5. **Given** a deactivated user, **When** they request a reset, **Then** they see the same generic
   message but no usable link is sent.

---

### User Story 7 - Profile (Priority: P3)

A user updates their own name, time zone and password. Changing the password requires the current
password.

**Why this priority**: Useful but not required to start using the product.

**Independent Test**: Change name and time zone and confirm timestamps display in the new zone;
change password with the current password and log in with the new one.

**Acceptance Scenarios**:

1. **Given** a signed-in user, **When** they change their name or time zone, **Then** the change is
   saved and all times shown to them use the new time zone.
2. **Given** a signed-in user, **When** they change their password and provide the correct current
   password and a valid new one, **Then** the password changes and their other sessions end.
3. **Given** an incorrect current password, **When** they try to change their password, **Then**
   the change is refused.

---

### User Story 8 - Transfer ownership (Priority: P3)

The Owner transfers ownership to an existing, active Admin; the former Owner becomes an Admin.

**Why this priority**: Rare, but needed when the founding user leaves the company.

**Independent Test**: As Owner, transfer to an Admin; confirm roles are swapped and the tenant
still has exactly one Owner.

**Acceptance Scenarios**:

1. **Given** the Owner and an active Admin in the same tenant, **When** the Owner confirms the
   transfer (re-entering their password), **Then** the Admin becomes Owner and the former Owner
   becomes Admin in a single step.
2. **Given** a target who is not an active Admin of the tenant, **When** a transfer is attempted,
   **Then** it is refused.
3. **Given** any user other than the Owner, **When** they attempt a transfer, **Then** it is
   refused.

---

### User Story 9 - Audit log (Priority: P3)

Owners and Admins view a list of security events in their tenant, showing who did what, to whom,
and when.

**Why this priority**: Required for accountability (Constitution Principle VI) but the product is
usable without viewing it; events MUST be recorded from P1 onwards even before this view exists.

**Independent Test**: Perform a login, a failed login, an invitation and a role change, then
confirm each appears in the audit log with actor, action, target and time.

**Acceptance Scenarios**:

1. **Given** an Owner or Admin, **When** they open the audit log, **Then** they see their tenant's
   events newest first, each with actor, action, target, time (in their time zone) and source IP.
2. **Given** a Marketer or Analyst, **When** they try to open the audit log, **Then** access is
   refused.
3. **Given** a long audit log, **When** viewing it, **Then** it can be filtered by event type, actor
   and date range and is shown in pages.

---

### Edge Cases

- A sign-up verification link is opened after the 24-hour validity: the person is told it expired
  and can request a new one.
- Two people sign up with the same email (different letter case) at the same moment: only one
  account is created.
- An unverified sign-up is never completed: after 7 days it is discarded and the email becomes
  available again.
- A user is deactivated or has their role changed while they are mid-session: the change applies
  to their very next action.
- An invitation's inviter is later deactivated: the invitation stays valid (it belongs to the
  tenant, not the inviter).
- An invited person's role is changed by an Owner while the invitation is still pending: the
  invitation is revoked and re-issued with the new role.
- A user tries to deactivate themselves or change their own role: refused.
- A login lock expires: the failed-attempt count resets and the user can try again.
- Failed logins for an email that is not registered: same response and timing as a wrong password;
  recorded in the platform's security log, not in any tenant's audit log.
- Emails containing uppercase letters or surrounding spaces: trimmed and compared
  case-insensitively everywhere (sign-up, login, invite, reset).
- An ownership transfer and a deactivation of the target happen at the same time: the tenant still
  ends with exactly one active Owner.

## Requirements *(mandatory)*

### Functional Requirements

**Tenants and accounts**

- **FR-001**: The system MUST let a person create a tenant by providing company name, their name,
  work email and password, and MUST create the tenant only after the email is verified.
- **FR-002**: Sign-up verification links MUST be single-use and valid for 24 hours; the person MUST
  be able to request a new link.
- **FR-003**: The verified creator of a tenant MUST become its Owner.
- **FR-004**: Email addresses MUST be unique across the entire platform, compared
  case-insensitively after trimming whitespace.
- **FR-005**: Each user MUST belong to exactly one tenant.
- **FR-006**: Passwords MUST be at least 12 characters and MUST be rejected if they appear on a
  list of common or known-breached passwords. The same rule applies at sign-up, invitation
  acceptance, reset and profile change.
- **FR-007**: Sign-up MUST NOT reveal whether an email is already registered (see Story 1,
  scenario 5).

**Authentication and sessions**

- **FR-008**: Verified, active users MUST be able to log in with email and password and log out.
- **FR-009**: Login failures MUST show one generic message regardless of whether the email exists.
- **FR-010**: After 5 failed login attempts for an account within 15 minutes, the account MUST be
  locked for 15 minutes, during which all login attempts are refused.
- **FR-011**: Sessions MUST expire after 30 minutes of inactivity and after 12 hours regardless of
  activity.
- **FR-012**: Deactivating a user, resetting their password or changing their password MUST end
  their other active sessions immediately.
- **FR-013**: Unverified, deactivated and locked users MUST NOT be able to log in.

**Tenant isolation**

- **FR-014**: Every record this feature manages (users, invitations, audit entries, tenant
  settings) MUST belong to exactly one tenant, and every action MUST be limited to the acting
  user's tenant.
- **FR-015**: Requests for another tenant's records MUST be answered exactly as for a record that
  does not exist.

**Roles and permissions**

- **FR-016**: Each tenant MUST have exactly one Owner at all times.
- **FR-017**: The system MUST enforce the Permission Matrix below on every action, both in the UI
  and in the API.
- **FR-018**: Role changes MUST take effect on the affected user's next action.

**Invitations**

- **FR-019**: Owners and Admins MUST be able to invite a person by email with a role, as allowed by
  the Permission Matrix. Invitation links MUST be single-use and valid for 7 days.
- **FR-020**: Inviting an email that is already a member of the tenant MUST be rejected with a
  clear message; inviting an email registered to another tenant MUST be rejected with a generic
  message that does not reveal the other tenant.
- **FR-021**: Pending invitations MUST be listable, resendable (issuing a new link, invalidating the
  old one and restarting the 7 days) and revocable.
- **FR-022**: Accepting an invitation MUST require the invitee to set their name and a valid
  password, and MUST count as verifying their email.

**User management**

- **FR-023**: Owners and Admins MUST be able to view the user list with name, email, role, status
  and last login time.
- **FR-024**: Owners and Admins MUST be able to deactivate and reactivate users as allowed by the
  Permission Matrix. The Owner MUST NOT be deactivatable. Users MUST NOT deactivate themselves or
  change their own role.

**Password reset**

- **FR-025**: Users MUST be able to request a password reset by email. Reset links MUST be
  single-use and valid for 1 hour, and requesting a new link MUST invalidate earlier ones.
- **FR-026**: The reset request response MUST be identical whether or not the email is
  registered.
- **FR-027**: A successful reset MUST clear any login lock on the account.

**Profile and ownership**

- **FR-028**: Users MUST be able to change their name and time zone, and change their password
  after confirming their current password.
- **FR-029**: The Owner MUST be able to transfer ownership to an active Admin of the same tenant,
  after re-entering their password; the former Owner MUST become an Admin in the same step.

**Audit log**

- **FR-030**: The system MUST record these events with actor, action, target, tenant, time and
  source IP: sign-up, email verification, login, failed login, logout, account lock, invitation
  sent / resent / revoked / accepted, role change, deactivation, reactivation, password reset
  requested and completed, password change, profile change, ownership transfer.
- **FR-031**: Owners and Admins MUST be able to view, page through and filter (event type, actor,
  date range) their tenant's audit log. Audit entries MUST NOT be editable or deletable by any
  tenant user.
- **FR-032**: Passwords, reset links and verification links MUST never appear in the audit log or
  any other log.

**Platform-wide (from the constitution)**

- **FR-033**: Every capability in this feature MUST be available through the platform's
  documented, versioned API, which the UI also uses.
- **FR-034**: All times MUST be stored in UTC and displayed in the viewing user's time zone.
- **FR-035**: All user-facing text MUST be externalized for later translation, and all screens
  MUST meet WCAG 2.1 AA.
- **FR-036**: All emails (verification, invitation, reset, sign-up attempt notice) MUST be sent
  without delaying the user's request.

### Permission Matrix

| Action                                        | Owner | Admin                        | Marketer | Analyst |
|-----------------------------------------------|-------|------------------------------|----------|---------|
| View user list and pending invitations        | Yes   | Yes                          | No       | No      |
| Invite as Admin                               | Yes   | No                           | No       | No      |
| Invite as Marketer or Analyst                 | Yes   | Yes                          | No       | No      |
| Resend or revoke an invitation                | Yes   | Yes (Marketer/Analyst only)  | No       | No      |
| Change role to or from Admin                  | Yes   | No                           | No       | No      |
| Change role between Marketer and Analyst      | Yes   | Yes                          | No       | No      |
| Deactivate / reactivate an Admin              | Yes   | No                           | No       | No      |
| Deactivate / reactivate a Marketer or Analyst | Yes   | Yes                          | No       | No      |
| Edit tenant settings (company name, default time zone) | Yes | Yes                  | No       | No      |
| View audit log                                | Yes   | Yes                          | No       | No      |
| Transfer ownership                            | Yes   | No                           | No       | No      |
| Edit own profile and password                 | Yes   | Yes                          | Yes      | Yes     |
| Deactivate the Owner or change Owner's role   | No    | No                           | No       | No      |

Marketer and Analyst permissions for marketing content are defined by later features; in this
feature they can only sign in, view their workspace and manage their own profile.

### Key Entities

- **Tenant**: A customer company. Has a name, a default time zone, a status and a creation time.
  Owns all other records.
- **User**: A person in one tenant. Has name, email (unique platform-wide), role, status (active,
  deactivated), time zone, verified flag, last login time, and failed-login/lock state.
- **Role**: One of Owner, Admin, Marketer, Analyst. Exactly one Owner per tenant.
- **Pending Sign-up**: A sign-up awaiting email verification: company name, name, email, created
  time. Becomes a Tenant and Owner when verified; discarded after 7 days.
- **Invitation**: An offer to join a tenant: email, role, inviter, status (pending, accepted,
  revoked, expired), sent time, expiry.
- **One-time Link**: A verification, invitation or reset link: purpose, owner, expiry, used flag.
- **Session**: A signed-in period for a user: start time, last activity, end time.
- **Audit Event**: An immutable record of a security event: tenant, actor, action, target, time,
  source IP, outcome.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A new company can sign up, verify, invite a teammate, and have that teammate log in,
  end to end in under 5 minutes.
- **SC-002**: Automated tests attempt every cross-tenant read, list, change and delete for every
  record type in this feature, and 100% of attempts are refused (zero cross-tenant access).
- **SC-003**: Every cell of the Permission Matrix is covered by an automated test, and 100% pass.
- **SC-004**: 95% of verification, invitation and reset emails arrive within 1 minute of the
  triggering action.
- **SC-005**: A deactivated user loses access on their very next action, with no grace period.
- **SC-006**: 90% of first-time users complete sign-up and verification on their first attempt
  without contacting support.
- **SC-007**: Responses to login, sign-up and reset requests give no way to tell whether an email
  is registered (identical messages; no measurable difference in timing).
- **SC-008**: Every security event listed in FR-030 appears in the audit log within 1 minute of
  occurring.

## Assumptions

- Only the Owner can grant or remove the Admin role (least privilege, Constitution Principle VI).
  Admins manage Marketers and Analysts only.
- Idle session timeout is 30 minutes and absolute session lifetime is 12 hours (common SaaS
  defaults; can be tuned in planning).
- Sign-up verification links last 24 hours; unverified sign-ups are discarded after 7 days.
- The tenant's default time zone and each new user's time zone are taken from the browser at
  sign-up or invitation acceptance, and can be changed later.
- Tenant settings in this feature are limited to company name and default time zone; billing-level
  settings arrive with the billing feature.
- Audit events are kept for at least 1 year.
- The common/breached password list is a well-known published list checked without sending the
  full password to any third party.
- Lockout counts failures per account, not per IP; IP-based rate limiting of the login form is
  handled platform-wide (Constitution: per-tenant and platform rate limits).
- Out of scope: single sign-on (SAML/OIDC), two-factor authentication, billing and plans, users in
  multiple tenants, custom roles, API keys, deleting a tenant.
- Depends on an email delivery capability able to send transactional emails; choice of provider is
  a planning decision.
