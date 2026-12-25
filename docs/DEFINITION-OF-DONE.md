# Definition of Done — The Five iOS

## Where to run what

| Where | Useful proof | Not proved there |
|---|---|---|
| PC / WSL | Edit Swift, inspect contracts, review diffs, run portable tooling. Use one branch per owner and a ready PR to `main`. | A Windows/Linux check does not compile the native iOS app or run Apple's simulator. |
| Public GitHub Actions, standard `macos-26-intel` | Xcode 26+ with Swift 6.2+, package tests and an unsigned iPhone simulator build. Use a booted simulator and actual UI assertions for screen changes. Record the commit, OS/device, language, assertions passed and any missing cases. | A compile alone proves neither a successful launch nor a tap, RTL layout, VoiceOver interaction, or staging backend behavior. This is a temporary automated machine, not a remote desktop. |
| Private staging / physical iPhone | Opt-in testing with approved synthetic accounts: authenticated behavior and real-device paths that the simulator cannot settle. | Do not publish employee data, credentials or logs from real sessions in PRs, screenshots or CI artifacts. |

Standard runner compute is [free for public repositories](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). Use job summaries by default. Save small, synthetic-only screenshots with short retention only within the available free storage allowance. Do not enable a larger runner, paid service or Apple signing to run a simulator check.

## Pull Request DoD
- [ ] If it closes a gap with the website: the row is removed from [WEB-PARITY.md](WEB-PARITY.md) and the box is ticked in the linked issue.
- [ ] Targets `main` through a reviewed ready PR (never a direct push). A main merge does not authorize signing, hosted verification, or release.
- [ ] Zero hardcoded role-name checks — gated via `CoreEntitlements` capabilities.
- [ ] Zero hand-written `/v1` API paths or DTOs — uses generated OpenAPI client.
- [ ] Zero cross-imports between `FeatureHR`, `FeatureWorkplace`, and `FeatureFinance`.
- [ ] All user-facing strings localized in EN & AR with RTL layout verified.
- [ ] VoiceOver labels & Dynamic Type verified on modified/new UI.
- [ ] SwiftLint, SwiftFormat, unit tests, and relevant snapshot tests pass in CI.
- [ ] Public repo hygiene verified (no secrets, plists, certs, or internal infra details).

## Sprint DoD
- [ ] Record merged, simulator-tested, privately staging-tested and physical-device-tested status separately for each issue. Never promote a scaffold, skipped job or mocked response to live proof.
- [ ] Verify signed staging builds on TestFlight when #2/#5 are ready, with owner-approved signing and separate staging identity. Until then mark TestFlight **not verified**; simulator work can continue.
- [ ] OpenAPI spec synced with latest backend contract; zero contract drift warnings.
- [ ] Sentry crash-free sessions checked and P0/P1 regressions resolved.
- [ ] Handoff blockers for the next sprint flagged in `The-Five-Hr` at least 1 sprint ahead.

## App Store Release Gate ("The Five")
- [ ] Five HR and Workplace are both feature-complete and merged.
- [ ] Zero "Coming Soon" tabs, disabled switcher items, or placeholder screens.
- [ ] Standalone HR, standalone Workplace, linked HR+Workplace, and live custom-role edits pass full QA matrix.
- [ ] Legal/PDPL biometric consent, App Privacy labels, and in-app Account Deletion verified.
- [ ] Cold start, memory footprint, 120Hz scroll smoothness, and IPA size pass performance audit.
- [ ] EN & AR App Store metadata, screenshots, and demo reviewer account ready.
