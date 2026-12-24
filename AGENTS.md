# Engineering Guardrails — The Five iOS

These rules apply to every engineer and coding agent contributing to `the-five-ios`.

## Non-Negotiable Architecture Rules
1. **No hardcoded role checks.** Never branch UI or logic on role names (`owner`, `hr`, `admin`, `manager`). Always gate via `CoreEntitlements` capability checks (`session.can("<product>.<domain>.<action>")`). Keep `roleLabel` display-only.
2. **No hand-written API models or endpoint paths.** All `/v1` network calls and DTOs must be generated from the shared OpenAPI 3.1 spec via `swift-openapi-generator`.
3. **Zero direct cross-imports between product packages.** `FeatureHR`, `FeatureWorkplace`, and `FeatureFinance` must never import each other. Cross-product navigation and linked workflows communicate solely through tiny route/event contracts in `CoreContracts`.
4. **No "Coming Soon" tabs or dead switcher entries.** Never ship placeholder product cards or disabled tabs to App Review. Only render products that are complete, enabled, and entitled for the signed-in workspace.
5. **Single Token Owner.** Store only the refresh token in Keychain. Keep the short-lived access token in memory only. Protect token refresh with an actor-based single-flight lock so concurrent `401` responses trigger exactly one refresh.
6. **Idempotent writes.** Every mutating endpoint that requires `Idempotency-Key` must generate a stable UUID per user action (preserved across retries).

## UI, Localization & Accessibility Rules
7. **Bilingual EN/AR + RTL.** Every user-facing string must be localized in both English and Arabic (with proper plural rules). Keep Western Arabic numerals (`0–9`) in Arabic UI for dates, times, IDs, and currency amounts.
8. **VoiceOver & Dynamic Type.** Every reusable `DesignSystem` component and screen must expose meaningful accessibility labels/traits and adapt cleanly to Dynamic Type sizes.
9. **Keep views small and composable.** Avoid monolithic screen files; decompose complex flows into focused view models and subviews.

## Workflow & Public Repo Safety
10. **Target `main`.** All day-to-day iOS PRs must target `main`; use reviewed pull requests, not direct pushes. Signed distribution and private hosted staging verification remain separate gates.
11. **Public repo hygiene.** Never commit secrets, certificates, provisioning profiles, plist keys, DSNs, personal emails, internal hostnames, or proprietary backend source code. See `docs/PUBLIC-REPO-HYGIENE.md`.
12. **Tests required.** Every PR must pass SwiftLint/SwiftFormat, unit tests, OpenAPI contract checks, and EN/AR snapshot tests (for UI changes).
