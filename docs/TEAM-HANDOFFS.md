# Cross-Team Handoffs — When & What to Ask

Use this checklist when a dependency becomes relevant. A handoff request is not evidence that an API, device or credential is ready.

---

## 1. HR / Backend Team

| When to Ask | What to Request | Private Tracking Ref |
|---|---|---|
| **Sprint 0 (Immediate)** | Confirm the public-safe contract revision and the first read-only operation against the staging API. The client candidate is [#52](https://github.com/bassam1998new-ops/the-five-ios/pull/52); do not create a second generator or put staging credentials in this repository. | `The-Five-Hr #2749` |
| **Sprint 0 → Sprint 1** | Confirm which revision and operations are deployed on staging. Branch promotion is a separate release decision, not a prerequisite for editing or simulator work. | `The-Five-Hr #2757` |
| **Sprint 1** | Finalize contract polish: `Accept-Language` behavior (server localization vs client error-code mapping), `/v1/session` camelCase fields, and ISO-8601 `date-time` formats with timezone rules. | `The-Five-Hr #2752` |
| **Before Sprint 2** | Whitelist **The Five** iOS bundle IDs in push registration schema, add APNs visible-alert payload support, and lock down a shared push `type` enum (including `permissions_updated`). | `The-Five-Hr #2750` |
| **Before Sprint 2** | Require `platform` on `GET /v1/config`, seed the `ios` App Store config row (min version + EN/AR maintenance copy), and finalize `X-App-Version` / `426` enforcement. | `The-Five-Hr #2751` |
| **Before Sprint 2** | Serve `/.well-known/apple-app-site-association` (AASA) and ensure password reset, invite, and email confirmation links support Universal Links. | `The-Five-Hr #2753` |
| **Before Sprint 2** | Deliver the product entitlements & flat capability permissions contract (`products[]` standalone/linked + `permissions[]` capability strings + live refresh triggers). | `The-Five-Hr #2754` |
| **Before Sprint 6** | Stabilize Workplace API OpenAPI schemas, capability keys, and HR ↔ Workplace linked route contracts. | Workplace roadmap |

---

## 2. Android Team

Android keeps its own lane on `staging`. We coordinate on **shared specs and contracts**, while keeping codebases strictly independent:

| When to Ask | What to Request / Reuse | What NOT to Copy |
|---|---|---|
| **Sprint 1 (Design System)** | Share user journeys, failure states, the approved screen inventory, and versioned EN/AR strings/plurals. Confirm available counts and mappings before importing; maintain the existing catalog parity goal under #10. | Use [the approved native iOS design](ARCHITECTURE.md#3-design-language-v10). Do not copy Android fonts, colors or layouts as the iOS visual source. Verify VoiceOver and Dynamic Type. |
| **Sprint 2 (Auth & Push)** | Confirm token-refresh edge cases (Keystore/Keychain lifecycle, single-flight refresh) and align on the shared push `type` routing enum so iOS and Android open identical destinations. | Do **not** copy hand-written network paths or models (iOS generates all paths from `openapi.json`). Note: backend/Android path alignment is tracked internally in `The-Five-Hr #2755`. |
| **Sprint 3 (Check-in)** | Compare QR, geofence, and AWS Face Liveness error/retry states so employee UX stays consistent across platforms. | Do **not** port legacy check-in code. |

---

## 3. Product Owner, Apple & Legal

| When to Ask | What to Confirm | Private Tracking Ref |
|---|---|---|
| **Sprint 0** | Confirm separate staging and production bundle identities and the owning team privately. Only enable signed staging delivery after the intended staging scheme/identity and workflow approval are verified (#2/#5); do not post credentials, request a paid service, or treat an unsigned simulator run as TestFlight. | iOS Phase 0 |
| **Before Sprint 2** | Final decision on **Google Sign-In**: if enabled on mobile, iOS **must** also implement **Sign in with Apple** (App Store Guideline 4.8). | `The-Five-Hr #2756` |
| **Before Sprint 3** | Approved EN/AR permission purpose strings (Camera, Location, Photos, Face ID) and biometric liveness consent copy. | iOS Phase 3 / 6 |
| **Before Sprint 6** | Go/No-Go readiness for Workplace integration before App Store submission. | iOS Phase 5 |
| **Sprint 8** | Legal sign-off on Egypt PDPL / cross-border biometric data handling, Privacy Policy URL, App Store Privacy Nutrition Labels, and phased release approval. | iOS Phase 6 |
