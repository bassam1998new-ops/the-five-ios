# The Five iOS - 0 to Launch Roadmap

**Cadence:** 2-week sprints starting **Monday, Dec 28, 2026**
**Release Strategy:** Complete **Five HR** end-to-end inside **The Five** modular shell first (Sprints 0-5), integrate **Workplace** once ready (Sprints 6-7), and submit **The Five** to the App Store in Sprint 8.

---

## Takeover checkpoint

**Development branch policy:** Use `main` for all iOS development PRs. The `staging` branch in the historical checkpoint below is retained for history, not an integration target. Private hosted staging verification and signed distribution remain independent owner-gated checks. See [#56](https://github.com/bassam1998new-ops/the-five-ios/issues/56) for later exact native acceptance evidence.

**Baseline: December 24, 2026, `staging` at [fd69fc1](https://github.com/bassam1998new-ops/the-five-ios/commit/fd69fc1834dc9069b80a120c966ca070cf854cef).** Check the current PR head before continuing; these are facts about that commit, not a release announcement.

| Work | Verified baseline | Next evidence needed |
|---|---|---|
| AppShell and nine Swift packages (#3) | Boundary checks and an unsigned simulator build exist. Normal launch displays “The Five”. Feature roots, sign-in and entitlements are scaffolding. | First signed-in employee flow; do not count a rendered gallery as a working product screen. |
| Design (#8–#11) | Design Language v1.0 foundations landed in [#51](https://github.com/bassam1998new-ops/the-five-ios/pull/51). Components and navigation are in [#53](https://github.com/bassam1998new-ops/the-five-ios/pull/53), not this baseline. | Fix the PR check, exercise synthetic EN/AR and light/dark states, and get the owner's visual review **before #53 merges**. Wire the shared string catalog and reusable simulator proof once; do not rebuild the gallery. |
| API contract (#4) | [#52](https://github.com/bassam1998new-ops/the-five-ios/pull/52) built generated Swift against the checked-in contract. A successful compile is not live staging API proof. | Review the exact contract version and generator adaptations. Verify one generated read-only staging request privately, without copying real records into public CI. |
| Build/release (#2, #5) | Free public-repo macOS CI runs package checks and an unsigned simulator **build**. It does not launch the app or run UI tests on this baseline. | Add a launch-and-interact simulator gate (#11). Signing, separate staging identity and actual TestFlight delivery remain owner-gated; a skipped upload is not delivery. |
| Observability (#6) | Runtime hooks, request IDs and sanitization are implemented. Default crash/analytics adapters are no-ops. | Connect the app and network to the same configured adapters; demonstrate correlation with a synthetic error. Real vendor delivery and a physical-device startup measurement are separate evidence. |

**Next usable milestone:** An employee signs in to a fake staging workspace, sees only permitted Home content, and signs out. Build the token/session owner (#15), the smallest real sign-in path (#13), and server-driven capabilities (#16) before the Home read (#21). Use generated operations, never invented routes. Show the difference between no access, a legitimate empty result, and an unavailable source. Reuse reviewed components; no other product tab appears just because its Swift package exists. Exercise the supported/maintenance/update gate (#18) when its contract is available. Keep larger issue scopes open until all their checks pass.

## Sprint schedule (planning estimates, not completion evidence)

| Phase | Sprint | Dates | Focus | Exit Criteria |
|---|---|---|---|---|
| **Phase 0: Foundation (#1)** | Sprint 0 | Dec 28, 2026 - Jan 8, 2027 | Apple setup, SPM modular workspace, OpenAPI codegen, GitHub Actions macOS CI, Sentry + PostHog | Empty modular shell builds and passes tests on macOS CI; Staging TestFlight pipeline ready; OpenAPI generator wired |
| **Phase 1: Design System (#7)** | Sprint 1 | Jan 11 - Jan 22, 2027 | Design Language v1.0 semantic tokens, native system typography, shared SwiftUI primitives, EN/AR strings & RTL, VoiceOver + snapshot suite | All core primitives documented with EN/AR RTL snapshots and VoiceOver audit passing |
| **Phase 2: Shell, Auth & Switcher (#12)** | Sprints 1-2 | Jan 11 - Feb 5, 2027 | Auth (email/MFA/reset/terms), Keychain single-flight refresh, CoreEntitlements, Product Switcher, /v1/config, APNs & Universal Links | User signs in on staging, refreshes tokens safely, receives APNs alerts, and sees capability-gated shell + switcher |
| **Phase 3: Five HR Core (#20)** | Sprints 2-4 | Jan 25 - Mar 5, 2027 | Home, Notifications, Attendance & Check-in (GPS/QR/Face Liveness), Corrections, Leave + uploads, Payslips/Docs (PDFKit), Profile/Settings/Account Deletion | Full employee self-service HR flows QA-verified in EN & AR on real iOS devices |
| **Phase 4: Five HR Ops & Manager (#27)** | Sprints 4-5 | Feb 22 - Mar 19, 2027 | Approvals inbox, People directory, Payroll/Settings/Reports/Audit/view-only Billing, Work Tools & Hiring (entitlement-gated), Dina AI SSE chat, Finance slot interface | Full Five HR experience (employee + manager + HR admin) complete on Staging TestFlight |
| **Phase 5: Workplace Integration (#34)** | Sprints 6-7 | Mar 22 - Apr 16, 2027 | Integrate FeatureWorkplace package, cross-product linked routes (HR <-> Workplace), standalone vs linked vs custom-role QA matrix | Standalone HR, standalone Workplace, linked HR+Workplace, and live role edits all pass QA |
| **Phase 6: Launch Hardening (#38)** | Sprint 8 | Apr 19 - May 1, 2027 | PDPL & biometrics compliance sign-off, device/RTL/offline/a11y QA pass, cold-start/memory/IPA audit, App Store submission | **The Five** approved on App Store Connect with phased release |

---

## Landing-Order Dependency Graph (Independent vs Blocked Units)

### Wave 0: Independent Starter Units (Start Day 1 in Parallel)
- **#2** Apple Developer setup (Owner portal access)
- **#3** Modular Swift Package workspace (zero external blockers)
- **#6** Observability day 1 (after #3)

### Wave 1: Unblocked by Workspace (#3) & Android Specs
- **#5** Unsigned PR checks and simulator builds (need #3, not #2). Signed staging distribution is a separate owner-gated check under #2/#5.
- **#8** Approved native v1.0 tokens and system fonts (merged in #51; no bundled font files)
- **#9** Core SwiftUI component library (depends on #8)
- **#10** EN/AR localization & RTL mirroring (depends on #8)
- **#11** Accessibility baseline & snapshot suite (depends on #9, #10)

### Wave 2: Confirm the contract and owner dependencies

A tracking reference identifies a dependency, not its current state. Read the pinned generated contract and verify the relevant operation before declaring a client task ready or blocked.
- **#4** OpenAPI 3.1 client generation (review #52 against its source contract; see the [backend handoff](TEAM-HANDOFFS.md#1-hr--backend-team)).
- **#15** Keychain token owner & single-flight refresh (depends on #4)
- **#13** Auth flows (depends on #4, #9, and the single session owner in #15; requires validated auth/session contract)
- **#14** Social login gate (blocked by Owner decision `The-Five-Hr #2756`)
- **#16** Entitlements & flat capability engine (depends on #15; requires validated products and permissions contract)
- **#17** AppShell wiring for the reviewed #9 Product Switcher and CoreContracts router (depends on #9, #16; do not implement a second switcher)
- **#18** /v1/config?platform=ios & force-update gate (depends on #4; requires validated iOS configuration contract)
- **#19** APNs visible push & Universal Links (depends on #2; requires push registration and association handoffs)

### Wave 3: Five HR Core & Ops (Parallelized Once Wave 2 Lands)
- **#21** Home read needs #13/#15/#16 and a documented API. Inbox deep links need #19; APNs is not a prerequisite for a foreground Home read.
- **#22** Attendance & Check-in (depends on #4, #21; blocked by Legal biometric consent copy)
- **#23** Attendance history & corrections (depends on #22)
- **#24** Leave & signed uploads (depends on #4, #21)
- **#25** Payslips & Documents PDFKit (depends on #4, #21)
- **#26** Profile, Settings, Sessions & Account Deletion (depends on #10, #15)
- **#28** Approvals inbox (depends on #16, #23, #24)
- **#29** People directory & HR docs (depends on #16, #25)
- **#30** Payroll, Settings, Reports, Audit & view-only Billing (depends on #16, #25)
- **#31** Work Tools & Hiring (depends on #9, #16)
- **#32** Dina AI SSE streaming chat (depends on #4, #15)
- **#33** Finance contract slot (depends on #17)

### Wave 4: Workplace Integration & App Store Launch Gate
- **#35** Integrate FeatureWorkplace (depends on #17; blocked by Workplace APIs & specs)
- **#36** HR <-> Workplace linked workflows (depends on #17, #35)
- **#37** Standalone vs linked vs custom-role QA matrix (depends on #36)
- **#39** Legal/PDPL & App Privacy labels (depends on #22, #26; blocked by Legal sign-off)
- **#40** Full device/RTL/offline/VoiceOver QA pass (depends on #37)
- **#41** Performance & binary size audit (depends on #40)
- **#42** App Store Connect submission as "The Five" (depends on #39, #40, #41 and Workplace merged)

---

## What Stays Unproven Until Real Code, APNs Keys, and Physical Devices Exist

1. **TestFlight signing and App Store validation:** Unproven until Apple Developer Team ID, bundle IDs, and App Store Connect API keys are provisioned (#2, #5).
2. **APNs delivery from terminated state and Universal Links via Apple CDN:** Unproven until APNs .p8 key is active, AASA is served, and pushes/links are tested on a physical iPhone (#19).
3. **Physical hardware flows:** Camera QR focus speed, indoor GPS geofence accuracy, AWS Amplify Face Liveness verification, and biometric permission prompts cannot be verified on Simulator (#22).
4. **Real VoiceOver gesture ergonomics and 120Hz ProMotion hitch rates:** Snapshot tests catch layout regressions, but true scroll smoothness and screen-reader navigation require physical iPhones running Release builds (#11, #40, #41).
5. **Live multi-product and role-edit behavior:** Standalone HR, standalone Workplace, linked HR+Workplace, and live owner permission revocations stay unproven until Workplace staging APIs and 4 staging test orgs are live (#35, #37).
6. **Production SSE resilience and App Store Review outcome:** Cellular-to-Wi-Fi SSE handoffs (#32) and final Apple Review approval (#42) are proven only during Release Candidate soak and submission.

---

## App Store Submission Gate

Per product strategy, **App Store submission waits until Workplace is finished and merged** into **The Five**.
- No "Coming Soon" tabs or placeholder product cards may appear in any submission build.
- Finance ships in a subsequent release once its backend and product specs are ready (only an internal, hidden Swift interface slot exists beforehand).
