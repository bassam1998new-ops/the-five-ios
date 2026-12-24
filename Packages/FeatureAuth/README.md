# Native auth feature (#13)

This package handles signed-out and gated journeys. It is not a second router, token
store, or demo authentication implementation.

## Integrate

Add the local `FeatureAuth` package/product to AppShell (`project.yml` and the checked-in
project) and the shared focused Swift package test list in the single integration pass.
It expects the shared #15 session actor and CoreNetwork generated client factory,
the shared #10 localization catalog, and approved website wordmark components.

Construct a stable model once with the shell's shared session actor and the explicitly
selected environment:

```swift
let workflow = GeneratedAuthWorkflow(network: network, serverURL: approvedURL)
let model = AuthFeatureModel(session: session, workflow: workflow)
```

Mount `AuthFeatureView(model:arabic:onLanguageChange:onSessionChanged:)` while signed out
or gated. Keep one shared model per session owner. Restore through `AuthSession` first.
The callback is a state-change signal: the shell must re-read authoritative current
session state before routing; never route on a UI-only password/OTP condition. Only an
authorized session scope can enter protected app navigation. Shared sign-out remains
the owner's `AuthSession.signOut()`, including when invoked from auth.

No generated request occurs merely by opening sign-in or entering reset. Native reset
only requests the neutral, enumeration-safe email on an explicit submit. There is no
reset completion endpoint in this pinned contract. MFA factors come from the
challenge-scoped generated API, not a fabricated code or universal OTP requirement.
Only supported verified TOTP factors are offered. Verification rotates tokens and
revalidates using the generation-fenced session owner. Terms-required stays blocked
until approved current terms content/version is available; no invented acceptance,
sign-up or OAuth.

## Focused proof and remaining gates

- Feature model synthetic tests cover invalid email, existing passwords, typed
  credential failures, verified TOTP/retry, no supported factor, terms gate,
  neutral reset, delayed sign-in and MFA results after sign-out.
- CoreNetwork fixture transport tests cover actual generated request/response
  operations, typed status failures without free-form provider text, MFA challenge
  credential/no fabricated workspace header, and reset without a password.
- DesignSystem code-input tests exercise Arabic/Persian digit normalization, paste
  normalization, leading zero and bounded length. These are not proof of OS clipboard.
- Before calling the feature ready, run the joint native package/build checks on the
  exact integrated commit, test real keyboard/autofill/TOTP input/paste, EN/AR/RTL,
  Dynamic Type and VoiceOver on an actual simulator, and review the changed visuals.
  Clipboard transport timeout remains an independent unproved device path.
- Staging credentialed acceptance uses an owner-authorized synthetic account only,
  with the approved API configuration. No real email, account, signing, distribution,
  live provider, or production action is performed by these tests.
