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
./scripts/sync-openapi.sh --source /path/to/openapi.json
./scripts/sync-openapi.sh --check
```
