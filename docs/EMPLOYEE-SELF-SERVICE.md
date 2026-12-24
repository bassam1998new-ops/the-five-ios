# Employee self-service read lanes

## Scope and evidence

This source introduces independently granted FeatureHR leaf views. It does not activate routes, credentials, or network calls against a deployed service. The employee subject is an explicit verified employee ID paired with the current session scope, not a role, person ID, selected route, or organization label. The limited unlinked Work Space admits account-only Me and no own-employee reads.

| Journey | Native source | Pinned generated read | Live hold |
| --- | --- | --- | --- |
| Own Attendance | Month selection, exact received day, day information and recorded event list | `getAttendanceMe`, `getAttendanceMeDay` | Response lacks authoritative employee/tenant echo and completeness; numeric summaries and status/time semantics require certification. |
| Own Payslips | Year selection, received published list, exact ID and run detail, amounts and lines | `listMyPayslips`, `getMyPayslipDetail` | Response lacks subject echo and publication/completeness proof; money/issued-at contract needs verification. PDF URL, download and sharing deliberately absent. |
| Own Documents | Native list/search of received metadata, exact selected metadata row | `listDocuments` with explicit employee ID | Generic endpoint is not proven own-only; every row must echo the exact requester employee ID, no certified completeness or scoped download. No file action or invented file type. |
| Me | Account-only identity, optional independently granted employee contact and employment sections | `getOwnProfile` | Exact user/org/person echo checked in projection; live activation still requires trusted application authority and route admission. No avatar URL fetch, profile writes, or duplicate settings. |

No attendance correction, work timer, request/reply/cancel, document download/upload, payroll PDF, profile edit or HR notification mutation can be inferred from these reads. Existing Leave read remains independent. A native Leave write draft should remain synthetic until actual own-leave grant, workday quote/revision, idempotency, correction and receipt semantics are proven.

## Integration seam

Instantiate `EmployeeSelfServiceModel` with an explicit `EmployeeSelfServiceAPIProviding` and `SessionAuthorizationProviding`. Until reviewed server authority exists, the only release provider is `HeldEmployeeSelfServiceAPI`; it has no endpoint/transport and returns unavailable. Admit independent grants and verified own employee ID via `setAccess(scope:ownEmployeeID:grants:)`. Call `retire()` synchronously on account, organization, authority/space navigation epoch or session retirement. A same-scope epoch replacement still requires retirement before re-admission. Each in-flight request is fenced by scope, read ticket and access revision; an old response cannot publish into a new selection, and unauthorized/forbidden responses clear all old personal results.

Bind only physically implemented, independently authorized destinations to the four public native leaf entries with the same current model and explicit `FiveAppLanguage`. The native caller owns NavigationStack, tabs, language change, auth and sign-out. Each native detail route is derived from a current received list row. Documents search is local to received rows; partial is not full history. Unknown, denied, loading, unavailable, verified empty and verified numeric zero are distinct. Native labels and EN/AR text use EmployeeJourney catalog and existing DesignSystem. Dates are Gregorian date-only or actual UTC instants explicitly labeled; device locale is not workplace timezone. Counts, timestamps and amounts are not synthesized by views.

`GeneratedEmployeeSelfServiceFixtureAPI` is DEBUG-only, requires a synthetic scope prefix, in-process injected transport and a fixed invalid hostname. The generated projection marks fixture-attendance counts as verified only for explicit synthetic fixture values. A small fixture-known paid/released vocabulary is not a closed live-server status enum. Production does not use these projections, infer publication from a string, or fall back to legacy network reads. Future live adapters must prove server authority and complete subject/source semantics before returning any values.

## Verification status

Local portable checks are not Apple compilation, installed simulator proof, live server proof or a release. Required next integration gate: complete Swift package tests and typecheck on Mac, then a single native fixture run covering each read list/detail, EN/AR, Dynamic Type, keyboard search, VoiceOver/hit areas, and scope switch/late completion. On actual staging, use separate approved synthetic linked and unlinked accounts, negative cross-subject/org cases and independently granted domain scopes; do not enable real reads before the typed app-authority contract and server-side proofs are complete. Only then consider each employee action with an independently reviewed contract, never a visual placeholder as functionality.
