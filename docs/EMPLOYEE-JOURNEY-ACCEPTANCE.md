# Employee journey acceptance — #10, #11, #6 and #56

Scope: first authorized read-only employee journey, starting from staging d9886ea1.
A synthetic test or an installed unsigned simulator app is not a live staging sign-in.
Keep issue #56 open until the integrated, authorized journey is evidenced.
No signing, customer records, private credentials, paid runners, provider calls, or release.

## First-journey acceptance matrix

| Gate | Required evidence before claiming the slice works |
|---|---|
| Signed-out and native authentication (#13) | Cold launch signed out unless a current session is validated. Native email/password input: sensible keyboard/autofill, secure text, visible show/hide, localized validation, no password/key echoed in logs or screenshots. Invalid credentials use a generic message. Offline, unavailable, and throttled states explain what to do and never create a session. MFA only uses the supported generated challenge and factor. Six-digit paste/leading zeros and cancel/Back must retain the correct attempt and ignore late results. Existing owner/provider constraints on password reset, social auth and terms remain. |
| Session lifecycle (#15) | Exact user/session/organization/person IDs and fresh generation. Concurrency proof: one refresh for competing eligible requests, one permitted retry; invalid refresh clears durable credential, transient/network failure does not claim revocation. Sign-out clears local authorization immediately even if remote sign-out fails. Old attempts, old credentials and delayed results cannot reopen data. Use fake storage and transport for automatic tests. |
| Configuration (#18) | A verified iOS platform contract before an installed app can treat service availability as established. Distinct loading, unavailable, maintenance and update-required states; never assume another platform's config or allow access on unavailable authority. |
| Route and capability (#16/#17) | Fail closed on absent, unknown, expired, stale or revoked authority, not role names. One authorized product opens the exact permitted HR destination. Unauthorized route attempts, hidden/unreleased product, unverified link and cross-workspace snapshot do not show protected content. Current product and route disappear before permission refresh or account switch can await a response. |
| Own Home (#21) | Only the positively verified, current employee identity for their own organization/person is shown. If authority or identity is unavailable, state that instead of a fake profile or fabricated metrics. No unauthorized company-wide count. |
| Own Leave read (#24) | Own subject only, typed generated response and validated employee association. Render exactly received records; limited coverage is not a complete history. A search that matches none is a received-list search, not an empty server result. Successful verified complete-empty and an actual numerical zero differ from failed, partial, denied and unavailable. Dates remain the same calendar day in both languages. No leave creation, balance estimate or approval mutation in this read-only slice. |
| Scope changes | On foreground authority refresh, permission loss, account/organization switch or logout, hide route and employee data together; dismiss detail sheets, clear loaded rows, search, local pagination and identifiers. New content loads only after the new scope is authorized. A late old result must not restore either a route or a record. |
| Language (#10) | Switch language independently of device language or employee account, using the same content, route ID and allowed capabilities. Native visible controls and accessibility names in both languages; keep IDs, email and numeric values isolated LTR where necessary. Western 0-9 digits, strict date-only parsing, real Arabic zero/one/two/few/many/other day forms. Do not translate user-entered text, invent currencies, or infer timezone from interface language. |

## Native UI assertions (#11)

The runner owner owns the single shared simulator workflow and UI target; each run must
name exact code revision, device/runtime, locale, appearance and executed nonzero test count.
The test should traverse one genuine synthetic journey, not simply render a gallery.

- EN and AR: authenticate with reviewed synthetic fixtures, open allowed Home, open own
  Leave, inspect a named fixture row, switch language, go back, sign out. Verify the same
  route/row ID survives only where scope remains current. Verify old data cannot be reopened.
- Verify unknown/denied access and unavailable first read are not empty/zero. Retry once;
  verify pending duplicate suppression and honest feedback. No fixture proves a real
  endpoint or live capability authority.
- Compact phone and larger accessibility sizes (AX3 or larger, AX5 where practical):
  no clipped heading, unit or button, scroll to final records, keyboard safe areas and
  input focus; 44-point actionable hit areas. EN/light, AR/RTL/dark plus both languages
  in the opposite appearance where changed controls differ. Verify each control has its
  meaningful label and trait. Read-only rows must not expose mutating actions.
- Check RTL order, directional navigation, native sheet Close/swipe and focus restoration.
  System date/number formatting must not replace the Western-digit policy in app text.
- Test Reduce Motion, Increase Contrast and native material fallbacks on available supported
  runtimes. Do not require decorative motion, haptics or device-only features in a simulator.
- **Native localization resource gate:** the built DesignSystem resource bundle must include
  both en.lproj and ar.lproj with EmployeeJourney.strings. The app can test
  `FiveLocalization.hasCompiledCatalog(language:)`. SwiftPM command-line DEBUG may read
  the same raw catalog instead of compiled resources; a package test alone cannot certify
  native translation delivery. Screenshot output must show actual English/Arabic copy,
  not raw keys or English fallback.

Capture only synthetic data at the exact tested revision. Evidence must distinguish
source-only checks, executed unit tests, simulator assertions, live private staging
verification, owner visual review, and physical-device testing.

## Local automated quality evidence

- Named EmployeeJourney catalog contains agreed shell/auth/Home/own-leave/config/shared
  state labels. Manual EN/AR key pairs are scoped to this vertical; old DEBUG galleries,
  unrelated HR modules and the full Android string/plural inventory are deliberately not
  claimed migrated. Add each new visible label/accessibility name to the catalog before
  accepting its feature; review Arabic wording natively.
- Localization tests compare both language key sets and exact translations, check missing
  entries, six Arabic day-count categories, zero and negative-input distinctions, Western
  digits, strict Gregorian date-only roundtrip and display-only LTR isolation.
- Employee journey acceptance tests combine the actual session owner, typed router and
  read model with fake storage/transport/data. They explicitly apply scope updates that the
  UI coordinator must implement. They prove data/route retirement and stale-authority rejection,
  not native view wiring; the lane-specific async race and transport tests remain complementary.
- Reporting failure tests capture one correlated error and breadcrumb using a fake recorder
  and only approved method/status/request ID/optional compile-time route template. Raw path,
  error description, failing URL, arbitrary metadata and unknown user-defined domain/code are
  not forwarded. No real provider is configured or tested. The generic analytics and
  breadcrumb APIs still require an approved typed event schema and private delivery proof
  before enabling a vendor. Keep #6 open.
- Record executed test counts and revision only after the integrator runs native checks.
  The development computer is not a Mac: no claim of Swift compile, device accessibility,
  production readiness or provider delivery is made by source-only work.

## Blocked dependencies, not implementation shortcuts

1. Live session authority and organization/employee relationship must be typed and verified;
   the open-ended authority object must not be used as guessed product/route grants.
2. Config platform support must be verified for iOS. Backend source review identified unsafe
   Home zero/empty fallbacks on dependency failure and unguarded aggregate counts.
   Do not expose those as verified metrics. A scoped own-profile read is distinct.
3. Own Leave coverage/cursor and balance are distinct backend contracts. Limited response
   windows can be shown as received-only, not as complete lists; no inferred balance.
4. Use an approved fake staging employee and separate authorized workspace for private live
   acceptance. Public CI receives no credentials, real data, private logs or hosts.
5. Actual physical VoiceOver review, Dynamic Type ergonomics, haptics,
   keyboard/password/OTP device behavior, hardware performance, supported OS materials,
   consent/privacy and signed distribution remain distinct pending gates. No skipped TestFlight
   upload or green compiled-only run establishes any of these.
