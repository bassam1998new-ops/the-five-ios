# Definition of Done — The Five iOS

## Pull Request DoD
- [ ] Targets `staging` branch (never direct to `main` except planned architecture/release promotions).
- [ ] Zero hardcoded role-name checks — gated via `CoreEntitlements` capabilities.
- [ ] Zero hand-written `/v1` API paths or DTOs — uses generated OpenAPI client.
- [ ] Zero cross-imports between `FeatureHR`, `FeatureWorkplace`, and `FeatureFinance`.
- [ ] All user-facing strings localized in EN & AR with RTL layout verified.
- [ ] VoiceOver labels & Dynamic Type verified on modified/new UI.
- [ ] SwiftLint, SwiftFormat, unit tests, and relevant snapshot tests pass in CI.
- [ ] Public repo hygiene verified (no secrets, plists, certs, or internal infra details).

## Sprint DoD
- [ ] All committed sprint issues merged to `staging` and verified on Staging TestFlight build.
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
