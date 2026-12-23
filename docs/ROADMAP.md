# The Five iOS — 0 to Launch Roadmap

**Cadence:** 2-week sprints starting **Monday, Dec 28, 2026**
**Release Strategy:** Complete **Five HR** end-to-end inside **The Five** modular shell first (Sprints 0–5), integrate **Workplace** once ready (Sprints 6–7), and submit **The Five** to the App Store in Sprint 8.

---

## Sprint Schedule

| Phase | Sprint | Dates | Focus | Exit Criteria |
|---|---|---|---|---|
| **Phase 0: Foundation** | Sprint 0 | Dec 28, 2026 – Jan 8, 2027 | Apple setup, SPM modular workspace, OpenAPI codegen, GitHub Actions macOS CI, Sentry + PostHog | Empty modular shell builds & tests green on macOS CI; Staging TestFlight pipeline ready; OpenAPI generator wired |
| **Phase 1: Design System** | Sprint 1 | Jan 11 – Jan 22, 2027 | Settings V85 tokens, self-hosted fonts, ~30 SwiftUI primitives, EN/AR strings & RTL, VoiceOver + snapshot suite | All core primitives documented with EN/AR RTL snapshots & VoiceOver audit passing |
| **Phase 2: Shell, Auth & Switcher** | Sprints 1–2 | Jan 11 – Feb 5, 2027 | Auth (email/MFA/reset/terms), Keychain single-flight refresh, `CoreEntitlements`, Product Switcher, `/v1/config`, APNs & Universal Links | User signs in on staging, refreshes tokens safely, receives APNs alerts, and sees capability-gated shell + switcher |
| **Phase 3: Five HR Core** | Sprints 2–4 | Jan 25 – Mar 5, 2027 | Home, Notifications, Attendance & Check-in (GPS/QR/Face Liveness), Corrections, Leave + uploads, Payslips/Docs (PDFKit), Profile/Settings/Account Deletion | Full employee self-service HR flows QA-verified in EN & AR on real iOS devices |
| **Phase 4: Five HR Ops & Manager** | Sprints 4–5 | Feb 22 – Mar 19, 2027 | Approvals inbox, People directory, Payroll/Settings/Reports/Audit/view-only Billing, Work Tools & Hiring (entitlement-gated), Dina AI SSE chat, Finance slot interface | Full Five HR experience (employee + manager + HR admin) complete on Staging TestFlight |
| **Phase 5: Workplace Integration** | Sprints 6–7 | Mar 22 – Apr 16, 2027 | Integrate `FeatureWorkplace` package, cross-product linked routes (HR ↔ Workplace), standalone vs linked vs custom-role QA matrix | Standalone HR, standalone Workplace, linked HR+Workplace, and live role edits all pass QA |
| **Phase 6: Launch Hardening** | Sprint 8 | Apr 19 – May 1, 2027 | PDPL & biometrics compliance sign-off, device/RTL/offline/a11y QA pass, cold-start/memory/IPA audit, App Store submission | **The Five** approved on App Store Connect with phased release |

---

## App Store Submission Gate

Per product strategy, **App Store submission waits until Workplace is finished and merged** into **The Five**.
- No "Coming Soon" tabs or placeholder product cards may appear in any submission build.
- Finance ships in a subsequent release once its backend & product specs are ready (only an internal, hidden Swift interface slot exists beforehand).
