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

### Package responsibilities (target architecture)

These are ownership boundaries, not a claim that each service is live. See the [dated implementation checkpoint](ROADMAP.md#takeover-checkpoint) before building on a module.
- **`AppShell`:** Thin iOS app target ("The Five"). Owns app launch lifecycle, `/v1/config?platform=ios` maintenance/force-update gating, APNs & Universal Links handling, and the **Product Switcher** (automatically hidden for single-product orgs).
- **`CoreContracts`:** Tiny shared navigation routes, push target enums, and cross-product link descriptors. Allows `FeatureHR` and `FeatureWorkplace` to jump to each other when `linked` without importing one another.
- **`CoreAuth`:** Keychain refresh-token storage, in-memory access token, actor-based single-flight token refresh lock, workspace header injection, and sign-out / session revocation.
- **`CoreNetwork`:** `URLSession` transport + `swift-openapi-generator` client, UUID `Idempotency-Key` middleware for mutating requests, `limit`/`offset` pagination helpers, signed PUT upload (300s expiry; 5 MB avatars/selfies, 10 MB docs), and SSE streaming via `URLSession.bytes` (for Dina AI).
- **`CoreEntitlements`:** Parses server-issued `products[]` (`standalone` vs `linked`, `linkedTo[]`) and flat `permissions[]` capability keys. Exposes `session.can("hr.leave.approve")` and `session.isLinked("hr", with: "workplace")`. Refreshes on app foreground, `permissions_updated` push, or `403` response.
- **`CoreObservability`:** Sentry crash reporting + PostHog product analytics, tagging network failures with `X-Request-Id`.
- **`DesignSystem`:** System typography and semantic tokens; shared SwiftUI components, RTL layout, VoiceOver and Dynamic Type. UI components receive display state; server capability and session rules belong in the core modules.
- **`FeatureHR` / `FeatureWorkplace` / `FeatureFinance`:** Independent packages linked by AppShell. Product entry must be both released and entitled before it appears in navigation; linking a package does not enable that product.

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

## 3. Design Language v1.0

[Approved foundations (#8)](https://github.com/bassam1998new-ops/the-five-ios/issues/8) and the [merged implementation (#51)](https://github.com/bassam1998new-ops/the-five-ios/pull/51) guide new screens. Do not import Android styling into native iOS screens.

- Use [semantic colors, geometry, typography, motion and haptics](../Packages/DesignSystem/Sources/DesignSystem/Tokens/). Both light and dark appearances are supported. Primary actions are near-black in light mode and near-white in dark mode. Blue is the brand mark, not the primary button fill.
- Use Apple's system fonts (SF Pro/SF Arabic), Dynamic Type and Western digits (`0–9`). Do not add font binaries. Use semantic system symbols or an approved custom mark; verify directional symbols in RTL.
- Use the [glass surface wrapper](../Packages/DesignSystem/Sources/DesignSystem/Materials/GlassSurface.swift), not OS checks repeated in screens. It selects native glass on iOS 26+, a material on earlier supported versions, and a solid surface for Reduce Transparency or Increased Contrast.
- Keep the existing iOS 17 deployment target. A build on a newer simulator does not validate the older fallback. Record the runtime actually tested, and keep untested device/OS combinations open under [#40](https://github.com/bassam1998new-ops/the-five-ios/issues/40).
- Follow the component-specific spacing/radius tokens, 44-point minimum tap target, and accessibility labeling. UI changes need EN/AR, light/dark and accessibility evidence; a gallery build is not evidence of live data or permissions.
