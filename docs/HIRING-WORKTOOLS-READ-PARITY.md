# Hiring and Work Tools — review-only read implementation (#31 / #64)

This slice targets the current customer Management Space, not a future Workplace product. It is a native interaction implementation with synthetic, independently scoped data. It **does not** enable live management routing, grant permissions, write data, call hiring/AI providers or assert a hosted staging pass.

## Exact pinned public contract

Baseline runtime: `e90b67fc61795554baf2a65d446a51328e103e11`. Public generated OpenAPI JSON SHA-256: `dac3889c00d7fbcc3a5c981987b353e1122cdfc2d3cd4a984db049b3c3d34064`. The following GET operation IDs and response schemas are present; fixture JSON is validated against these exact schemas and generated Swift decoding tests are provided.

| Native destination | Existing generated read operation(s) | Supported review experience / explicit held parts |
| --- | --- | --- |
| Tasks | listTasks / TasksListResponse | Search, open/completed filter, due local date/time and priority, permitted selected-row snapshot notes. No separate GET detail. Create/reminder/complete/delete or replay not wired. |
| Calendar | listCalendarEvents / CalendarEventsListResponse | Search and fixture status filter, title, kind, start/end and permitted selected-row snapshot location. No raw call links, applicant identity or separate GET detail. Real actions and scheduling remain held. |
| Projects | listProjects / ProjectsListResponse; getProject / ProjectDetailResponse | Active/on-hold/completed, search, separate detail and individually permitted role/date membership (no guessed employee names). Membership changes/assignment/write held. |
| Assets | listAssets / AssetsListResponse | Search by title/code/category, fixture available/assigned filter, permitted selected list snapshot with location. No separate GET detail; assignment, return, asset events/writes held. |
| Roles | listHiringRoles / HiringRolesListResponse; getHiringRole / HiringRoleDetailResponse | Open/placed/archived, search, department/city/priority/vacancies and separate authorized detail. Related application count requires independent grant. Salary/compensation fields never projected. Roles/scorecards/offer actions held. |
| Candidates | listHiringCandidates / HiringCandidatesListResponse; getHiringCandidate / HiringCandidateDetailResponse | Active/archived, warm, talent pool, search, safe selected candidate detail. No email/phone/salary, raw role IDs or files; associated applications need current canonical localized stage/role/source scope. Candidate transitions/comparison/offers/import/archive/activation and writes held. |
| Pipeline | No canonical pipeline aggregate / stage registry / scoped application list in pinned contract | Truthful unavailable state. Do not assemble a fake pipeline from separate candidate/role detail reads. |

Status fields without a documented closed enum (for example calendar/asset) use explicit **synthetic review labels**, not invented server semantics. A current verified server adapter must use canonical values and localized labels rather than extrapolate fixture statuses. Search/filter operate on loaded rows only; reveal more never invents a server cursor. Unverified/incomplete empty responses are unavailable, not zero.

Current web feature parity also includes hiring links/editor, public careers and offer handoff, hiring settings/scorecards, interviews and approvals; separate scope remains #64/#67/#19, not silently complete. Existing read registrations are not proof of canonical per-subject/related/field authorization or hosted availability. Separate owner-approved typed authority/row scope and current source-reader/field-redaction contracts are prerequisites for real adapters. Do not copy older Android endpoint strings, call undocumented URLs or treat response `canManage` as an action grant.

## Integration seam (DEBUG preview only until current authority contracts exist)

- `HiringWorkToolsReadModel(api:authorization:pageSize:)` owns a route-local read window; the release-safe default provider always returns unavailable.
- Pass `HiringWorkToolsAccess(scope:authorityRevision:navigationEpoch:surface:permission:)` from the existing shell after **independent** list/detail and related-subject grants; every grant is an explicit validated scope, never from role/title or route visibility. `setAccess(nil)` synchronously retires selected detail, search, filters, records and pending generations. Per-request response identity is checked; mismatched/foreign/duplicate/malformed data rejects the whole view. No persistent cache. Membership and role-aggregate count require separate grant.
- Synthetic fixture factory `HiringWorkToolsFixture(scope:authorityRevision:navigationEpoch:surface:arabic:)` is compiled only under DEBUG. Use a disposable synthetic session and fixture authorization, create model from `fixture.api` then set `fixture.access`. Do not put the fixture into the production routing graph or share it with live credentials.
- Mount `HiringWorkToolsReadScreen(model:arabic:)` in the existing native router. It uses native List/search/status selection/refresh, and a native sheet for current permitted detail. No fake success or inert mutation CTA. Separate detail fetch is fixture-only; snapshot details explicitly say no separate retrieval.
- No shared router, localization manifest or generator changes. This isolated lane currently uses direct explicit bilingual copy; consolidate into shared named localization catalog at integration without changing behavior.

## Evidence

- Nine GET operation/response mappings checked against the pinned public OpenAPI JSON; all nine synthetic payloads pass exact JSON Schema Draft 2020-12 validation. Added three generated-type decoder tests and nine read-model tests for scoped fixture screens, no-call deny/unknown/pipeline, complete/limited empty, local filter/reveal, mismatched/foreign/duplicate identity, independent detail/association/count grants, stale navigation/sign-out, and no fixture fallback in release.
- Native SwiftFormat 0.62.1 portable source check passes (formatting only). Swift compiler/SwiftUI runtime/SwiftLint SourceKit unavailable in this cloud environment: Swift unit tests, strict full lint and all native screens remain pending the single authorized combined Mac review. No CI, live API, actual device, signed app or changes to public repository performed by this lane.
