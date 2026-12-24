# Session owner

The app must create one injected `AuthSession` per app lifecycle, with an environment-specific Keychain service and a `GeneratedSessionTransport`. The parameterless initializer is unconfigured and cannot grant access. Neither a locally decoded token nor a role name grants a route.

- Sign-in begins an opaque attempt; completion and MFA verification must return that attempt. Only the generated session operation may publish an active scope. A challenge credential is memory-only and is not a feature credential.
- Keychain stores only the refresh credential, device-local and accessible while unlocked. Access tokens and scope are memory-only. The app must not retain user feature data between account/workspace generations.
- A foreground/permission revalidation retires the previous generation. A successful renewal within the same active context retains the generation but replaces the credential revision. Concurrent renewal shares one task; a late rejected old revision uses the already rotated credential.
- A generated read client is pinned to a scope and fences subsequent results. It retries one safe body-less read after a rejected access credential, never a mutation. Feature models must also discard stale decoded responses. An organization's identifier is not a physical workplace identifier; no undocumented header is invented.
- A confirmed invalid refresh clears local credentials. Transient service failures, invalid or foreign identity responses and storage failures withhold authority, rather than rendering old feature data. Sign-out always retires in-memory state first and attempts local clearing independently of the network. A failed local clear is unavailable, not a successful logout.
- Keychain writes occur only after authoritative same-context validation. If the server rotates a refresh credential and validation becomes unavailable before the write, a process restart may require sign-in again. No unverified candidate is persisted to preserve availability.
- The current published schema has an untyped authority object and no verified physical workspace-selection or terms-version source. Do not infer product permissions, switch an organization locally, or bypass MFA/terms. These require an explicit checked contract.

Synthetic tests cover session establishment, races, renewal, revoked refresh, scope retirement, storage faults, generated lifecycle transport and request replay. Native simulator Keychain round-trip is isolated to a unique fixture item. All tests require the coordinated Swift/macOS check; no live service calls are needed.
