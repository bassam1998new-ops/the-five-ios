# Entitlements and routes (#16 / #17)

## Ownership and current boundary

The native shell takes a verified session scope (account, session, organization,
person and generation), not a role label. CoreEntitlements owns a typed
credential-free authority snapshot with an explicit validity deadline and
product visibility. The authorization source must supply exact capability
names and eligibility; a UI label is not a server permission.

The generated session response currently contains an open-ended authority
object, not a typed products/capabilities/expiry contract. **The live policy is
unverified and denies access.** A missing adapter, failed refresh, malformed
snapshot, or expired snapshot leaves the UI unavailable rather than granting
HR based on sign-in. A valid snapshot with zero navigable products instead
shows a no-product state. The unit test grant strings are deliberately named
fixture-only strings; no production data or names are inferred from them.

Legacy mobile and the generated API are different contracts. Do not alias
their operations or infer a capability mapping from their labels. A real
server adapter needs the agreed product visibility, exact route capabilities
(including own leave and its identity scope), expiration/refresh semantics,
and proof of admission for the selected workspace. Home metrics remain held
until upstream failures and unauthorized aggregates are distinguished from
true zero. Dina remains absent: the generated specification describes
streaming, conversations, artifacts and limits, but the intended deployed
service, entitlement and authorized provider/allowance path are unverified.
We will not show chat with fake answers or start a paid request.

## Integration

- Create EntitlementScope from only SessionState.authorized, copying all
  fields from SessionScope; any other state clears the router and scoped
  feature models synchronously.
- Construct AppRouter with AppRoutingPolicy.unverified in live composition
  until a versioned, verified adapter is available. Tests may use an explicit
  synthetic policy. Do not make a fixture policy a release default.
- Establish scope, beginRefresh, and return only a typed snapshot matching
  the exact EntitlementRefresh ticket. A missing or invalid adapter calls
  fail(for:); a permission refusal, foreground revalidation or approved
  future authority-changed signal starts a new ticket immediately. New
  tickets, scope changes, backgrounding, and sign-out invalidate older
  results. No stored grant survives an authority generation change.
- Feature consumers must independently check their typed server read/write
  authorization and maintain the same identity fence. Clear cached protected
  feature data whenever router authority is not ready, even if session
  identity has not changed. A route is not a substitute for backend authorization.
- AuthenticatedShell binds the router and receives content only for mapped
  destinations. Map the actual Home/own-leave screen builder to these cases;
  the shell owns product selection, tabs, sign-out and language selection.
  It is not a source of feature data, login credentials or network calls.
- Use visibleRoute(at:), not a retained route from an earlier scope.
  navigationEpoch resets native navigation paths after authority changes.
  Product selection uses the approved native Menu/Picker only for two or
  more actually navigable products; otherwise the product header is static.
  Hidden, locked, unreleased and unimplemented products don't appear.
- Direct typed cross-product links require both explicit links and the
  destination capability. External URL routing (#19) is not registered
  here; unverified requests are refused rather than parsed as grants.
- Finance is excluded. Workplace is only exercised in pure router tests
  with explicit fixture routes; this work does not ship a Workplace tab.

## Evidence

Focused Swift package unit tests exercise default denial, exact capabilities,
expiry, invalid duplicate grants and route mappings, hidden/non-actionable
products, one/multi-product fixtures, linked/unlinked routing, revocation,
session-generation and workspace/account fences, background invalidation and
late completions. Run the combined package tests and the native EN/AR
authorized fixture shell with real controls before calling this reviewed.
The integrated shell requires the language catalog and owner-approved
website wordmark component. No provider invocation, real permission change,
public live session, universal link, signing or release proof is supplied
by this change.
