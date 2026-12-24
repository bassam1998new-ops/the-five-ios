## Summary
<!-- Briefly describe what changed and link the issue(s) it closes. -->
Closes #

## Module(s) Touched
- [ ] `AppShell` / `Core*` / `DesignSystem`
- [ ] `FeatureHR` / `FeatureWorkplace` / `FeatureFinance`

## Checklist
- [ ] PR targets `main` (no direct pushes)
- [ ] Uses generated OpenAPI client (no hand-written `/v1` paths or DTOs)
- [ ] Capability-gated via `CoreEntitlements` (zero hardcoded role checks)
- [ ] Zero direct cross-imports between `Feature*` packages
- [ ] Localized in EN & AR with RTL layout verified (digits `0–9` preserved)
- [ ] VoiceOver labels & Dynamic Type verified
- [ ] Unit tests & snapshot tests pass locally and in CI
- [ ] Public repo hygiene checked (no secrets, plists, certs, or internal infra info)
