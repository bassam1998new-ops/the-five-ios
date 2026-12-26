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
- **`CoreContracts`:** The page identifiers of every space, plus cross-product routes. Feature packages navigate with these identifiers and never import one another.
- **`CoreAuth`:** Keychain refresh-token storage, in-memory access token, actor-based single-flight token refresh lock, workspace header injection, and sign-out / session revocation.
- **`CoreNetwork`:** `URLSession` transport + `swift-openapi-generator` client, UUID `Idempotency-Key` middleware for mutating requests, `limit`/`offset` pagination helpers, signed PUT upload (300s expiry; 5 MB avatars/selfies, 10 MB docs), and SSE streaming via `URLSession.bytes` (for Dina AI).
- **`CoreEntitlements`:** Parses server-issued `products[]` (`standalone` vs `linked`, `linkedTo[]`) and flat `permissions[]` capability keys. Exposes `session.can("hr.leave.approve")` and `session.isLinked("hr", with: "workplace")`. Refreshes on app foreground, `permissions_updated` push, or `403` response.
- **`CoreObservability`:** The one place errors are reported from, tagged with `X-Request-Id`. It removes free text and private data, and decides which errors are worth a report (`UnexpectedErrorReport`). It knows no provider.
- **`Integrations/CrashReportsSentry`:** Sends those reports and crashes to Sentry. Off until a build is given `SENTRY_DSN` from a private xcconfig or build secret; `SENTRY_ENVIRONMENT` is one lowercase word such as `staging`. `SentryEventScrubber` removes every text and personal field before anything is sent. Product analytics (PostHog) has no provider yet.
- **`DesignSystem`:** System typography and semantic tokens; shared SwiftUI components, RTL layout, VoiceOver and Dynamic Type. UI components receive display state; server capability and session rules belong in the core modules.
- **`FeatureHR` / `FeatureWorkplace` / `FeatureFinance`:** Independent packages linked by AppShell. Product entry must be both released and entitled before it appears in navigation; linking a package does not enable that product.

### Layers, and what each one may do

| Layer | Owns | Never does |
|---|---|---|
| Server | Every rule. It checks each request again, whatever the app shows. | |
| `CoreNetwork` | Generated API client, retries and error kinds. | Decide who may see something. |
| Feature catalogue (`FeatureHR/Catalog`) | Which pages exist, and which of them this person may open. | Load data. |
| Page model (`...Model`) | Load, write and hold the state of one page. | Check the page's own permission or feature again. |
| Page view | Draw the state, in English and Arabic. | Call the API. |
| `AppShell` | Launch, sign-in, tabs and the current space. | Know anything about a single page. |

### The feature catalogue

One list says what the app contains. Everything else reads it: tabs, lists, the home page, search,
notifications and push messages.

| File in `Packages/FeatureHR/Sources/FeatureHR/Catalog` | Says |
|---|---|
| `HRPageCatalog.swift` | Each page's name, icon, tab, home group, server feature and permission |
| `HRFeaturePages.swift` | Each page's screen |
| `HRLinks.swift` | Which page each website link opens |
| `HRServerFeature.swift` | The server features the app knows |
| `HRSection.swift` | The sections of the permission record, and what a page may need from them |
| `HRWorkspaceAccess.swift` | The one place that allows or refuses pages |

**To add a page:** add its case to `ManagementSpaceDestination` or `EmployeeSpaceDestination`. The build
then fails until the page has an entry and a screen.

**Where checks belong:**
- A page that is open is allowed. Its model does not check the page's feature or permission again.
- `context.can(page)` is for a link or a part that belongs to another page.
- `context.has(feature)` is for a part of a page that has its own server feature, such as file upload.
- What a person may do with one row, such as approving a request, comes with that row from the server.
- To move to another page, call `context.open(page)`. Never build another feature's page.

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

- Use [semantic colors, geometry, typography, motion and haptics](../Packages/DesignSystem/Sources/DesignSystem/Tokens/). Both light and dark appearances are supported. The main button, links and the selected tab are brand blue (`primaryAction`, `brandMark`, and `AccentColor` in the app); everything else stays neutral. Page icons use `FiveIconTile` with the colour from `HRPageTint`. Keep it calm: one main button on a page, no gradients, and pictures only where Dina speaks or greets.
- Use Apple's system fonts (SF Pro/SF Arabic), Dynamic Type and Western digits (`0–9`). Do not add font binaries. Use semantic system symbols or an approved custom mark; verify directional symbols in RTL.
- Use the [glass surface wrapper](../Packages/DesignSystem/Sources/DesignSystem/Materials/GlassSurface.swift), not OS checks repeated in screens. It selects native glass on iOS 26+, a material on earlier supported versions, and a solid surface for Reduce Transparency or Increased Contrast.
- Keep the existing iOS 17 deployment target. A build on a newer simulator does not validate the older fallback. Record the runtime actually tested, and keep untested device/OS combinations open under [#40](https://github.com/bassam1998new-ops/the-five-ios/issues/40).
- Follow the component-specific spacing/radius tokens, 44-point minimum tap target, and accessibility labeling. UI changes need EN/AR, light/dark and accessibility evidence; a gallery build is not evidence of live data or permissions.
