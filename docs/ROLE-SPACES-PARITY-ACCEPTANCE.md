# Employee and Management Spaces - parity acceptance contract

## Scope and evidence levels

The goal is the current web product's usable Employee Space and capability-scoped
Management Space, rendered with native iOS interactions. Parity means the
same authority, subjects, records, business rules, actions, and truthful results,
not a copy of desktop layout. The existing first employee journey is the starting
point, not full parity. Android is an implementation reference, not an iOS nor
server-contract guarantee.

Keep each destination **open** until its typed contract, native UI, negative
tests, and evidence pass. The following is a testable acceptance inventory, not
a claim that these surfaces or endpoints already work on iOS. Do not publish
private server implementation details, personal data, credentials or actual
employee screenshots in this public repository.

| Evidence | What it proves |
|---|---|
| Source inventory | The reference product presents a capability; it does not prove server access, iOS compile, or behavior. |
| In-process synthetic tests | Model, states, authorization fences and business invariants through fake transport; no live authority. |
| Native package/simulator | Exact commit builds and runs real iOS UI; capture named checkpoints, executed nonzero assertions, device/runtime/locale/appearance. |
| Authorized private staging | One positive and one forbidden subject/action per relevant grant, using disposable test accounts and approved staging endpoints; not public CI. |
| Physical iPhone/review | VoiceOver, real keyboard/paste/autofill, device permissions, capture/export/share, Reduce Motion, haptics, supported OS material and owner visual sign-off; separate from signed release. |

## Landing and switcher

The server's current effective Management Dashboard access, never a title or
role-name comparison, is the landing decision. Explicit authority is necessary
for both Management and the personal Employee space. The personal employee
identity is distinct from account, session, organization and person identifiers.

| Fixture persona / authoritative state | What must open following sign-in | Switcher / prohibited surfaces |
|---|---|---|
| Linked employee only | Employee Home, or the first expressly permitted personal destination if Home is denied | No Management option, no company routes, no Dina/company counts. |
| HR + linked employee | Management Dashboard | Switch to own Employee Space only. HR scope does not leak team/company records into personal tabs. |
| Manager + linked employee | Management Dashboard | Switch to own Employee Space only. Manager team grants are limited to eligible reports, not all people; own data stays distinct. |
| Owner + linked employee | Management Dashboard | Same switch behavior, no automatic personal records for a founder/admin seat. |
| Recruiter or Finance + linked employee | Management Dashboard when actually granted | Only their effective Management capability set; personal payroll visibility does not grant management payroll or company finance. |
| Management only, confirmed unlinked, no verified Work Space grant | Management Dashboard | No Work Space switch; no fabricated employee, attendance periods, personal balance, payslip, documents, or own-person mutation. |
| Management + verified limited Work Space, confirmed unlinked | Management Dashboard | Switch to the limited Work Space Home/Me only when expressly allowed and implemented. No personal employee routes or reads. Home can show an independently verified scoped attendance pulse or permitted support/management shortcut, never fabricated own data. |
| Verified limited Work Space without Management grant, confirmed unlinked | First granted limited Home/Me | No Management option, personal employee ID, personal attendance, leave, pay, documents, or check-in. |
| Verified linked employee with Management denied | Employee | Hide Management even if title says Owner, HR or Manager. |
| Linked employee with an explicitly granted Management Dashboard despite their display title | Management Dashboard | Show the verified spaces and action scopes, regardless of display title. |
| Unknown authority / identity / ambiguous grant | Unavailable or no authorized space, not a guessed personal landing | No cached protected routes, no permission prompts that bypass authority, no hidden actionable controls. |
| Revoked/expired/scope changed | Clear visible routes and data before awaiting refresh; only open freshly authorized space | Old detail/sheet/draft/search cannot reopen, even for same user in a different organization or same organization with a new session. |

Exercise every row in both English and Arabic with synthetic identities. Do not
make a linked employee grant imply Management, or a Management grant imply a
linked employee or a personal mutation. For a permitted hybrid, switch in both
directions with a detail sheet/search/draft present and while a read is pending.
The new space must open its own stack, action set and subject after admission.
A same-scope switch may retain navigation identifiers only when still permitted;
never reuse protected row payloads across spaces. Verify the selected space and
available choices are mirrored/announced correctly.

**Approved limited Work Space:** a current staff member with a positively
verified unlinked identity can have an explicit limited Work Space grant,
not a fabricated personal employee record. Home and Me are the only
limited destinations, and each still requires its own verified and implemented
route. Unknown identity is not equivalent to verified unlinked identity.
Home may show a separately authorized organization attendance pulse only if
the current authority explicitly covers that pulse's scope and the source
can establish its data. Do not infer organization-wide access from Management,
a staff title, or a Work Space grant. The limited Me entry shows only verified
account/settings information; never reuse linked-person profile data. Existing
limited Work Space shortcuts may navigate to separately allowed management or
support routes, not silently grant personal upload, leave, or check-in. If
authority changes from linked to unlinked in the same session, retire personal
rows, detail/draft, queries and in-flight callbacks before admitting the limited
Home/Me. No personal request is sent even if an old linked screen or deep link
tries to reopen.

## Employee capability matrix

Personal data must be positively associated with the current linked employee
in the current scope. A missing section is not an empty list.

| Native destination / workflow | Positive and edge-case acceptance | Refusal / isolation acceptance |
|---|---|---|
| Home / getting started | Own identity, shift and today status, only verified personal summaries, check-in or eligible help; actionable personal tiles and request/upload shortcuts. Distinguish not configured, unavailable and no upcoming action. | No fake clock state, balance or metric from failed input; no company trend or teammate count from personal access. The approved limited Work Space organization pulse has its own independently authorized data scope. |
| Check-in/out and help | Server-supported method and requirements; native authorization prompts only on actual user action. QR/manual/location/camera/face/evidence flow as supported; cancellation, unsupported method and denied OS permission; verify actual new attendance status/receipt on retry. | Never fabricate attendance success, bypass proof or store biometric/evidence data in public artifacts. Lost response rechecks original operation; no duplicate check-in/out. Require approved private fixture for device/authority proof. |
| Attendance history | Own daily/monthly records and status; calendar/date filter, detail/back, correction/evidence requests and status; optional authorized work timer/board. Unavailable/missing schedule or incomplete session is not absence or zero work. | Reject foreign employee/date record, attachment and correction IDs. No team calendar or team verification action in own Attendance; optional scoped work board must be explicitly authorized and separated. |
| Leave read | Authoritative leave types, balances, requested days/workdays and status/history where supplied. Search/filter/pagination describe received vs full history. Own detail, thread, reason, decision, same dates/calendar in EN/AR. | Reject other employee's request, unknown workdays, false zero, unsupported/inactive type; never derive totals from partial data. |
| Leave request / reply / cancel | Native type/date/note validation, review with server workday quote, one submitted receipt, status/retry with original idempotency key. More-info reply and only cancellable request. Changed schedule/overlap/balance/already-sent conflict explains next action; back/cancel preserves or discards draft explicitly. | Recheck subject and permission on write; no self-approval, prohibited cancellation or duplicate mutation. No successful toast for unsent draft or timed-out response. |
| My payslips | Current released periods only; no-payroll vs no released records vs unavailable. Detail, exact currency/earnings/deductions/net, paid/available status, authorized PDF and Contact HR flow. | Reject foreign period/record and unreleased payroll; no guessed amounts, salary range, private bank details or document URLs. Share/export only the exact authorized artifact, no unintended recipient. |
| My documents | Own metadata/status, permitted preview/download, expiring policy, renewal request and upload to selected request. Native file picker, size/type/refusal, cancel/progress, retry and one receipt; refresh correct record. | Reject other subjects and stale/revoked renewal IDs; never expose signed links, private file contents or duplicate upload. No successful receipt before server acknowledgement. |
| My requests / HR help | Own service requests, categories, attendance/doc/pay questions, detail/status, required fields, send/retry/cancel and actual acknowledgement; only resolved support routes provided. | No fake sends, unrelated employee detail, unsupported shortcut, or unauthorized recipient. |
| Me / personal profile | Own identity and allowed self-edit fields, phone/emergency contact, HR correction request, current own pending request and cancellation. Read-only fields look and announce read-only. Away cover only eligible delegate/time scope; export own check-in record. | Reject foreign profile/employee/contact/cover/request, stale or conflicting delegate and unauthorized field change; no role/permission escalation, fabricated HR response or export. |
| Me / account | User-controlled language, notifications preferences (actual channels and save), password/reset where supported, device/session/security controls and sign out / all sessions where contract permits. | Denied notifications and server failure remain explicit; never promise email delivery or all-session revoke without receipt. Never log credentials or personal metadata. |

Native navigation should keep the established personal route set discoverable:
Home, Attendance, Payslips, Leave, Me, with Documents reachable from Home and
Me. A gate removes denied destinations rather than leaving a dead tab; if other
native organization is approved it must preserve reachability. No Employee-only
Dina/company-management shortcut.

## Management capability matrix

Management is the verified Management Dashboard grant, not a role title. The
normal manager reference is team scoped for People, Check-in, Leave, Assets,
Projects and Reports, with own Home/My Day and permitted AI; Payroll, Finance,
Documents, recruiting and administration are not manager defaults. Owner/HR
can have company sections; recruiting and finance roles have different scopes.
Defaults are test fixtures only, not a mobile permission source. Below, every
lane is conditional on the server's effective section, operation and subject
authority; individual denied grants always win. Do not fabricate a phone API or
substitute a broader query on failure.

| Management destination / workflow family | Positive and edge-case acceptance | Refusal / isolation acceptance |
|---|---|---|
| Dashboard / My Day | Authorized metrics, own tasks, next actions, scoped team pulse or company card only when source and grant establish it; localized real numbers and access request path. | No failed fetch rendered as zero, no broad counts leaked to manager; no hidden Employee payload. |
| People / teams | Scoped list, search, pagination, profiles, employee/record details and allowed edits; document and payroll access remain separate. Eligible team/read views, approved employee actions, invitations and offboarding where supported. | Assigned team/direct report vs same-org outsider vs other workspace; directory-only fields must not become full records. Denied salary, bank data, private documents or employment end hidden/blocked; no edits by read-only viewer. |
| Attendance / check-in | Team or company lists, week/month/day/person detail, request queue/correction/evidence review, required reason and verification; workplace/shift/method setup only separately authorized. | Reject non-report/foreign record, current self-approval, unauthorized device/face enrollment and setup, stale record or changed schedule; no raw biometric/evidence on public runner. |
| Leave / requests / approvals | Scoped queue and history, date/filter/detail/thread, request categories, approve/decline/more-info where authorized, mandatory reason and final server receipt. Handle stale decisions, retry and resolution. | Employee cannot approve own; no other-team requests or approver-only fields for viewer; repeated same outcome succeeds only by authoritative same-operation receipt, opposite outcome conflicts. |
| Documents / assets | Authorized scoped list/detail, policy/expiry/renewal, upload/download/assignment/change where available. Distinguish request vs completed upload, missing storage vs empty. | Manager's access to a person does not grant person documents or assets changes; files and links must be exact subject and scope, revoked grants hide data. |
| Projects / reports | Team or company slices, authorized project or report data, native drill-ins and exports, truthful filters and completeness. | Unknown and partial statistics not reported as verified counts/totals; check export authorization at use, no foreign data; do not assume deferred employee projects access. |
| Hiring / recruiting | Effective roles/pipeline/candidates, search/detail, archive, interview/calendar, hiring links/import/offers/related workflow settings when separately permitted. Preserve stage/role/candidate IDs and actual mutation receipts. | No ordinary manager default for recruiting; role-scoped data, private CV/attachment, interview and archive actions each independently authorized. No unapproved interview/model/notification sends in public CI. |
| Payroll | Effective payroll overview, employee records, runs, history, settings, payslips and related requests. Keep read/edit/manage/approve/pay distinct, currency/period/total exact, run version current. | Salary/privacy and bank-data restrictions enforced separately; report viewer cannot edit/approve/pay, no paid action from ambiguous result. No management payroll by default for manager/employee; personal payslip never widens this. |
| Finance / overview | Authorized company invoices, payment history, scoped finance reports and approved write operations, preserving exact amounts/currency/status. | Finance access independent from payroll and subscription; no amount/count leakage if denied; view-only cannot record/send/pay. |
| Dina / AI | Only verified authorized chat, context, files, approvals, automation/workflow, memory/knowledge, Daybook and supported tools. Native chat/file/result actions carry exact scope and actual receipt. | Employee-only access never inferred; actions reauthorized independently of generated content. No AI/provider calls in public fixtures; private data/tools/memory and approvals stay within current owner/workspace. |
| Administration / Settings / Account | Actual grant-filtered settings, role/access views, notifications/language/security, support, updates, audit/developer and allowed management features. Native explicit confirmations for consequential actions and account/session changes. | No management-only grant widens company settings or ownership-transfer authority, no hidden or stale roles, no unapproved destructive writes, external sends, provider connection or paid operation in fixtures. |

## Cross-feature state / test contract

For each supported read choose one complete path plus cases where relevant:

- Loading, first-load failure, offline, retry, denied, empty, verified zero,
  partial/truncated data, no local search match, unknown status/enum, schema or
  malformed response. No stale badge or count as truth; only backed data can
  persist, labeled according to freshness and exact scope. Unknown permission
  must not mount protected views or issue reads.
- Use two organizations, same-organization allowed/disallowed team subjects,
  linked vs unlinked identity, and a second authorized session; synthetic
  records carry unique sentinel IDs/labels and no real employee details.
  Verify underlying calls (subject, scope, attempt key) as well as visible UI.
- Retire loading state, query/filter/page, navigation/detail, drafts and pending
  callbacks when signed out, permission or employee link is revoked, scope
  changes, foreground revalidation starts, or space is switched. Dispatch
  delayed responses from retired scopes after fresh data displays and assert
  old record IDs and actions stay absent. Expiry and same-user/new-generation
  must be exercised separately.
- Permitted read-only routes have no hidden accessible mutation action.
  For each mutation, test disabled invalid input, native confirmation where
  needed, Back/Cancel, in-flight duplicate prevention, stale version,
  permission change before result, timeout/unknown outcome, safe same-key
  retry/status, server acknowledgement and return to the exact updated record.
  Never invent recovery or auto-replay an unsafe write.
- EN and AR: same authorized ID/action, full visible and accessibility copy,
  semantic status not color alone, Western digits, localized day/amount units,
  LTR isolation for email/identifiers, no calendar-day or currency changes.
  Validate complete compiled localization keys in the native app.
- Native 44-point hit targets, long names/large content at accessibility text
  sizes, text reflow, forms with keyboard and focus, screen-reader order and
  labels/traits (including switcher and modal dismiss), native back gestures,
  sheets/confirmation, focus restoration, print/file-share and system
  permissions where applicable. Verify both appearances; do not turn
  simulator screenshot quality into a VoiceOver/physical device claim.
- Motion/feedback is semantic, follows Reduce Motion, emits one acknowledged
  success/error notification per actual receipt, and never masks offline/
  permission failure; no duplicate native picker haptics.
- Observability is limited to approved event schema and sanitized status,
  method and request ID. Never transmit raw path, user content, file names,
  personal amounts, credentials or error descriptions; private vendor proof
  is separate.

## Efficient verification / completion

For each work wave retain the actual authorized feature list and surface-specific
test IDs, exact build revision, supported OS/device and EN/AR. Prefer a single
shared simulator run with bounded untouched synthetic PNG checkpoints; assertions
must still execute and fail if the path breaks. Package tests should cover
asynchronous races and guards so simulator tests exercise distinct end-to-end
behavior rather than duplicate every unit test. No ad hoc screenshot masks,
fake screens or synthetic successes.

Keep private contract availability and source evidence separate from public
test fixtures. Block the relevant destination if the typed backend authority,
subject, configuration, response completeness or write idempotency contract
is unavailable. Do not block independent fixture-only native implementation on
an unrelated endpoint, but mark the missing live gate. Physical testing and
signed release remain separate decisions. The first journey's existing
[acceptance spec](EMPLOYEE-JOURNEY-ACCEPTANCE.md) still applies.
