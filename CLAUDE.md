# Project guidance for Claude

The project constitution at `.specify/memory/constitution.md` overrides everything here.

## Security rules (always)

- Never read, print, search, copy or edit `.env` or any `.env.*` file other than `.env.example`,
  nor key/certificate/credential files (`*.pem`, `*.key`, `secrets/`, `credentials*.json`).
  These are blocked by `.claude/settings.json` and `.claude/hooks/block-secrets.ps1`; do not try
  to work around the block.
- Code reads credentials only from environment variables, referenced by name
  (for example `EMAIL_PROVIDER_API_KEY`). Never hard-code a key, password, token or connection
  string, not even in tests, fixtures, specs, plans, logs or commit messages.
- When a feature needs a new credential, add its name with an empty value to `.env.example` and
  tell the user to put the real value in their own `.env`.
- If a real secret ever appears in the conversation or the code, stop and tell the user so they can
  rotate it.

## Setup (once per clone)

```sh
git config core.hooksPath .githooks   # enables the Gitleaks pre-commit secret scan
winget install gitleaks               # required: the hook refuses commits without it
```
