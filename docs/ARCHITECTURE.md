# Architecture & Design System — The Five iOS

## 1. Modular Swift Package Topology

```text
                    +-------------------------------+
                    |      AppShell ("The Five")    |
                    |  Auth UI • Switcher • Push    |
                    +---------------+---------------+
                                    |
         +--------------------------+--------------------------+
         |                          |                          |
         v                          v                          v
+------------------+      +-------------------+      +------------------+
|    FeatureHR     |      | FeatureWorkplace  |      |  FeatureFinance  |
|  (Phase 3 & 4)   |      |     (Phase 5)     |      |  (Slot / Future) |
+--------+---------+      +---------+---------+      +--------+---------+
         |                          |                         |
         +--------------------------+-------------------------+
                                    |
             (Zero direct imports between Feature* packages)
                                    |
         +------------+-------------+-------------+------------+
         |            |             |             |            |
         v            v             v             v            v
  CoreContracts   CoreAuth    CoreNetwork   CoreEntitlements DesignSystem
                                    |
                            CoreObservability
```

### Package Responsibilities
- **`AppShell`:** Thin iOS app target ("The Five"). Owns app launch lifecycle, `/v1/config?platform=ios` maintenance/force-update gating, APNs & Universal Links handling, and the **Product Switcher** (automatically hidden for single-product orgs).
- **`CoreContracts`:** Tiny shared navigation routes, push target enums, and cross-product link descriptors. Allows `FeatureHR` and `FeatureWorkplace` to jump to each other when `linked` without importing one another.
- **`CoreAuth`:** Keychain refresh-token storage, in-memory access token, actor-based single-flight token refresh lock, workspace header injection, and sign-out / session revocation.
- **`CoreNetwork`:** `URLSession` transport + `swift-openapi-generator` client, UUID `Idempotency-Key` middleware for mutating requests, `limit`/`offset` pagination helpers, signed PUT upload (300s expiry; 5 MB avatars/selfies, 10 MB docs), and SSE streaming via `URLSession.bytes` (for Dina AI).
- **`CoreEntitlements`:** Parses server-issued `products[]` (`standalone` vs `linked`, `linkedTo[]`) and flat `permissions[]` capability keys. Exposes `session.can("hr.leave.approve")` and `session.isLinked("hr", with: "workplace")`. Refreshes on app foreground, `permissions_updated` push, or `403` response.
- **`CoreObservability`:** Sentry crash reporting + PostHog product analytics, tagging network failures with `X-Request-Id`.
- **`DesignSystem`:** Design tokens, bundled self-hosted fonts, ~30 reusable SwiftUI components, RTL mirroring, VoiceOver, and Dynamic Type support.
- **`FeatureHR` / `FeatureWorkplace` / `FeatureFinance`:** Independent product modules loaded only when opened and entitled.

---

## 2. Native Apple SDK Choices

| Capability | Framework / SDK |
|---|---|
| Networking & SSE | `URLSession` + `URLSession.bytes` + `swift-openapi-generator` |
| State Management | Swift `Observation` (`@Observable`) + Swift Concurrency (`async/await`, `actor`) |
| Secure Storage | Apple Keychain Services (refresh token only) |
| Camera & QR Check-in | `AVFoundation` |
| Geofence Check-in | `CoreLocation` |
| Face Liveness | AWS Amplify Face Liveness Swift UI |
| Payslips & Documents | `PDFKit` + QuickLook / Share Sheet |
| Push Notifications | Apple Push Notification service (APNs visible alerts) |

---

## 3. Design System Tokens ("Settings V85")

- **Appearance:** Light mode only (v1)
- **Core Palette:**
  - Brand Primary: `#0011A8`
  - Page Background: `#F3F6FC`
  - Grouped List Surface: `#F2F2F7`
- **Typography (self-hosted bundled fonts):**
  - Headings: **Poppins**
  - Body: **Mulish**
  - Monospace / IDs: **Spline Sans Mono**
  - Arabic: **Cairo** (preserve Western digits `0–9` across dates, numbers, and IDs)
- **Spacing Scale:** `4 / 8 / 12 / 16 / 20 / 24 / 32 pt`
- **Corner Radii:** `12 / 20 / 28 pt`
- **Iconography:** Lucide-style vector icon set (SF Symbols fallback where idiomatic on iOS)
- **Accessibility:** Every component ships with explicit VoiceOver labels, minimum 44x44 pt hit targets, AA contrast, and Dynamic Type scaling.
