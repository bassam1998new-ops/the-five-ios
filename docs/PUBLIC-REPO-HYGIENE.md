# Public Repository Hygiene

`the-five-ios` is a **public repository** (enabling GitHub Actions macOS runners). Every contributor must keep it strictly public-safe.

## NEVER Commit or Post in Issues/PRs
- API keys, tokens, signing certificates (`.p12`, `.p8`, `.mobileprovision`), or passwords
- Sentry DSNs, PostHog API keys, Firebase/Google `GoogleService-Info.plist`, or AWS credentials (inject via GitHub Actions Secrets / local untracked `.xcconfig.local`)
- Personal email addresses, phone numbers, or customer/employee data
- Internal server hostnames, infrastructure/deployment vendor details, or private operational metrics
- Source code, internal file paths, or security audit details copied from private repositories

## Safe Practices
- Store all CI signing & telemetry secrets in **GitHub Actions Repository/Environment Secrets**.
- Reference internal backend blockers by short issue pointer only (e.g., `Tracked in private backend repo The-Five-Hr #2749`) without pasting private implementation details.
- If a secret is ever committed by mistake, **rotate/revoke it immediately** and purge it from git history.
