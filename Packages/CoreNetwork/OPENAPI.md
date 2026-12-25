# CoreNetwork OpenAPI pipeline

`CoreNetwork` generates internal Swift types and a client from the committed
OpenAPI 3.1 contract.

- Contract: `Sources/CoreNetwork/OpenAPI/openapi.json`
- Generator config: `Sources/CoreNetwork/OpenAPI/openapi-generator-config.yaml`
- Lockfile: `openapi.sha256`

The generator plugin discovers `openapi.json` and `openapi-generator-config.yaml`
by filename anywhere in the target source tree. Both files live in `OpenAPI/`
so they stay beside the contract. A package-root config is not read by the
plugin.

`scripts/sync-openapi.sh` copies a backend contract, checks public-repo hygiene,
and applies deterministic generator transforms:

1. Declare referenced HTTP bearer security schemes that operations already name.
2. Rewrite OpenAPI 3.1 `anyOf: [T, {type: null}]` to `type: [T, "null"]`.
3. Add missing path parameters for templated paths.

Generated sources stay internal to `CoreNetwork`. Feature modules must not
import those types.

```bash
# Public CI: validate the committed snapshot and lock, without network access.
./scripts/sync-openapi.sh --check

# Trusted workspace: compare (read-only) with a separately obtained, approved
# upstream export. A mismatch fails the check: review it before running sync.
./scripts/sync-openapi.sh --check --source /path/to/approved-openapi.json

# After reviewing the change, update the normalized snapshot and both digests.
./scripts/sync-openapi.sh --source /path/to/approved-openapi.json
```

## Where the contract comes from

The server's export describes what it answers today. `scripts/compose-openapi.py` names its operations and types with the
ones the committed contract already uses, and keeps the committed typed shape for anything the server still marks
`x-not-available`. Every operation carries `x-live: true` or `false`; a screen for an operation that is not live must stay
behind its `/v1/config` feature flag.

```bash
python3 scripts/compose-openapi.py --live live.json \
  --previous Packages/CoreNetwork/Sources/CoreNetwork/OpenAPI/openapi.json \
  --out composed.json
./scripts/sync-openapi.sh --source composed.json
```

Public CI does not fetch private sources. Its snapshot check alone cannot
detect a newer upstream export or prove that a server is deployed. Run the
source comparison in a trusted workspace at handoff and whenever the source
changes. Live verification is separate: use the generated anonymous health
operation against the approved staging environment. Fixtures, a simulator
build, and a matching contract are not live API evidence.
