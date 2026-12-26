# Verified HR navigation projection

This source candidate consumes the optional `data.hr_spaces` in the backend
`GET /v1/session` export published by staging merge `0cd78349771ddc4ea857c1273d4da1b4113d4e66`
(#2838). It is not a deployed or signed application, and the export has
not yet been verified against the served staging deployment. A server that does not return a
current, valid projection grants neither space.

## One authority, two presentation spaces

- `management_home: true` admits Management Home first, with the existing page catalogue
  and separate feature/section scopes deciding all the other destinations. A broad reach
  alone never opens Management.
- A `linked` employee projection needs the same UUID as the current authority record;
  the typed admission exposes only that verified employee identity. Personal feature
  flags and explicit individual section denials remain separate.
- A `limited` projection exposes only Home and Me, and must not carry a link or contradict
  an explicit Me denial. `none` exposes no Employee Space, even if the old authority
  record contained a stale employee ID. A confirmed refusal of both spaces shows a
  different state from an unverified answer.
- A changed actor/org, invalid revision or membership generation, contradictory grant,
  malformed projection, or missing projection cannot widen access. If an access record
  changes during token refresh, the session generation also changes; unchanged refreshes
  retain the generation. Old page snapshots and late responses cannot grant access.

The projection is navigation, not API write authority. Generated API calls continue
to use the same signed-in scope and server authorization. No role string is used to
infer a space or a capability.

## Contract provenance and gate

The generated contract from that exact staging merge is 1,716,326 bytes, SHA-256
`c665676a6dc0ad3104153075e95a46ce9ed536f0b3c95782247cc6ee5b38c01e`. On the pinned
client baseline this was composed with `scripts/compose-openapi.py`, then normalized and
locked with `scripts/sync-openapi.sh`. The historical `info.x-live-sha256` field stores
the raw input hash; it does not prove that this candidate was served by a live service.
Only the optional projection and provenance changed in the normalized contract.
All previously defined paths and operations remain untouched (164 paths, 201 operations,
273 component schemas).

```sh
python3 scripts/compose-openapi.py \
  --live "$APPROVED_BACKEND_EXPORT" \
  --previous Packages/CoreNetwork/Sources/CoreNetwork/OpenAPI/openapi.json \
  --out "$COMPOSED_CONTRACT"
scripts/sync-openapi.sh --source "$COMPOSED_CONTRACT"
scripts/sync-openapi.sh --check --source "$COMPOSED_CONTRACT"
```

The pinned Swift OpenAPI Generator 1.14.4 makes inline oneOf variants typed enum cases.
The composer deliberately preserves `additionalProperties: false` only inside the
`hr_spaces` subtree. Generator 1.14.4's object decoder uses
`ensureNoAdditionalProperties`, and pinned Runtime 1.13.4 throws a decoding error
for unexpected keys. Other schema normalization remains unchanged. In the generated
client, the UUID format is represented as a string, so the adapter also checks its
UUID shape and its equality with the authority record.

The raw digest from the published staging merge matches the reviewed input exactly.
The client lock is therefore unchanged by publication. If a later export differs,
regenerate from that reviewed export and repeat the structural review. Before merging
the client, compile and run the focused Swift tests (including strict generated decoding and token-rotation invalidation), native
English/Arabic journeys, and signed-in staging scope checks. A portable composer
check, source review, fake-data test, or matching hash does not substitute for that
verification.
