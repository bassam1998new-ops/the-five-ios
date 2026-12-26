# Website and app: what is missing in the app

What people can do on the website that they cannot do in the iOS app yet. Compared on 25 December 2026 and checked again on 26 December by reading the code
of both, assuming every page is switched on. No screen was run for this, so treat a missing row as "not found", not as proof.

**65 gaps: 3 before staging testing, 26 should have, 36 can wait.** 55 of them need server work first.

## How to keep this list true

- This file and the linked issues are the list. Read them before comparing the two products again.
- The pull request that closes a gap removes its row here and ticks the box in the issue.
- A new gap gets a row here and a box in the issue for its area.
- File-level evidence for server work is tracked in the private backend tracker, #2795.

"Ready" means the server already offers it or the code for it is written. "App only" needs no server change.

## Order of work

Take the steps in order. Inside a step the lanes touch different folders of `Packages/FeatureHR/Sources/FeatureHR`, so they
can run side by side. "Server first" means the private server change ships, the contract is synced, and then the screen is built.

| Step | Lane | What to build | Folder | Issue |
|---|---|---|---|---|
| 1. Screens the server is ready for | Payroll | Bonuses, deductions, advances and loans on a person in a run | `Payroll` | #30 |
| 1. Screens the server is ready for | Hiring | Add a candidate, open and upload a CV, and the choice to email a candidate when their stage changes | `Hiring` | #64 |
| 1. Screens the server is ready for | Approvals | Payslip questions in the inbox, HR's answer, and notices that open the question | `Approvals`, `Notifications` | #28 |
| 1. Screens the server is ready for | Calendar | A month grid | `Calendar` | #31 |
| 2. Daily work, server first | Payroll | Salary, bank details, hours in a run, leaving a person out | `Payroll` | #30 |
| 2. Daily work, server first | Attendance | Edit a shift, switch a place off, manual entry, evidence review | `Attendance` | #60 |
| 2. Daily work, server first | Hiring | Offers, publish a role, interview results, edit a link, bring a role back, merge | `Hiring` | #64 |
| 2. Daily work, server first | Access | Members, invites and permissions, removing access, bank change review | `Company`, `People` | #62, #29, #28 |
| 3. One real test | Everyone | Real sign-in and check-in on a real phone, push, crash reports | | #4, #22, #19, #6 |
| 4. Dina and extras | Dina | Confirm an action, files, AI interviews if the owner wants them in the app | `Dina` | #32, #66, #67 |
| 5. Can wait | | The "Can wait" table | | |

## Before staging testing

| Area | Gap | Who | Server | Issue |
|---|---|---|---|---|
| Server and contract | The test server is live, but nobody has used the app on it with a real sign-in yet | Everyone | Ready | #4 |
| Notifications | Push is not connected to the phone | Everyone | Ready | #19 |
| Check-in | Check-in is built (location, office code, face check) and the test server answers it. It needs a try on a real phone with a real face | Employees | Ready | #22 |

## Should have

| Area | Gap | Who | Server | Issue |
|---|---|---|---|---|
| Google sign-in | People who only use Google must set a password first. Needs an owner decision, because Apple then asks for Sign in with Apple too | Everyone | Needs server work | #14 |
| Management home and approvals | The inbox has no payslip questions. The server can list and answer them | HR, finance | App only | #28 |
| Management home and approvals | Tapping a notice about a pay question opens the list of notices, not the question | Employees, HR, finance | App only | #28 |
| Management home and approvals | Bank account changes are reviewed on the website | HR, finance | Needs server work | #28 |
| People and HR documents | Cannot remove the access of someone who already signs in | Owners | Needs server work | #29 |
| Payroll | No screen for bonuses, deductions, advances or loans. The server is ready | HR, finance, owners | App only | #30 |
| Payroll | Salary, bank details and pay setup are read only or missing | HR, finance, owners | Needs server work | #30 |
| Payroll | Cannot leave a person out of one run | HR, finance, owners | Needs server work | #30 |
| Payroll | Cannot type in hours, overtime or days for a person in a run | HR, finance, owners | Needs server work | #30 |
| Dina chat | Dina can answer but cannot act: no confirm step and no approvals | Managers, HR, owners, recruiters, finance | Needs server work | #32 |
| Team attendance, shifts, places | Shifts and working days are in the app, but a shift cannot be edited | Managers, HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | The month and one person's month are in the app. No manual entry or review of check-in evidence | Managers, HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | Places can be added, edited, deleted and set on a map. They cannot be switched off | HR, owners | Needs server work | #60 |
| Finance, reports, audit | Charts cannot be exported, and the attendance chart shows only this month | Managers, HR, owners, finance | Needs server work | #61 |
| Company settings and access | No members, invites, roles or permissions | Owners, HR | Needs server work | #62 |
| Support | A support request cannot be given a file | Everyone | Needs server work | #63 |
| Crash reports | Built, and approved by the owner on 26 December 2026. Off until a build is given the report address, and not yet seen arriving from a real build | Everyone | App only | #6 |
| Hiring | No screen to add a candidate, or open or upload a CV. The server is ready | Recruiters, HR, owners | App only | #64 |
| Hiring | Moving a candidate to a new stage has no choice to email them. The server is ready | Recruiters, HR, owners | App only | #64 |
| Hiring | Candidates can be edited, archived and restored in the app, and notes and roles added. No candidate merge | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | No offers or contracts | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | Scorecards can be read and filled in from the first interview template. There is no choice of template and there are no interview results | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | Cannot publish a role to the careers page | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | A saved hiring link cannot be edited or switched off | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | A role can be archived but not brought back | Recruiters, HR, owners | Needs server work | #64 |
| AI interviews | AI interviews are missing: setup, sending, live view, review and transcript | Recruiters, HR, owners | Needs server work | #67 |

## Can wait

| Area | Gap | Who | Server | Issue |
|---|---|---|---|---|
| Sign-in | A second factor can be entered but not set up in the app | Everyone | Needs server work | #13 |
| Notifications | No notification preferences | Everyone | Needs server work | #19 |
| Notifications | Links in emails open the website, not the app. Needs the Apple account | Everyone | Needs server work | #19 |
| Employee home | No getting-started guide or recent activity | Employees | Needs server work | #21 |
| My attendance | No work timer | Employees, managers | Needs server work | #23 |
| Me and profile | No cover while away | Employees, managers | Needs server work | #26 |
| Me and profile | No photo upload, sign-in email change or check-in record download | Employees | Needs server work | #26 |
| Management home and approvals | Cannot set up leave types | HR, owners | Needs server work | #28 |
| Management home and approvals | No overview page | Owners, HR, finance | Needs server work | #28 |
| People and HR documents | Leave, pay and documents are not on the person's record, only links | HR, owners | Needs server work | #29 |
| People and HR documents | No import, bulk actions, export, archive or end of employment | HR, owners | Needs server work | #29 |
| People and HR documents | No document archive or renewal request | HR, owners | Needs server work | #29 |
| People and HR documents | People's photos are never shown, only initials | Everyone | Needs server work | #29 |
| Payroll | No attendance import, unpaid days, final settlement, payslip release or bank files | HR, finance, owners | Needs server work | #30 |
| Payroll | Settings leave out bank templates, approval policy and salary privacy | Owners, HR, finance | Needs server work | #30 |
| Payroll | Cannot correct a run that is already paid | HR, finance, owners | Needs server work | #30 |
| Payroll | No single list of advances and loans, and no way to give many people the same bonus | HR, finance, owners | Needs server work | #30 |
| Tasks, projects, calendar, assets | A task cannot be linked to a person or candidate | Managers, HR, recruiters | Needs server work | #31 |
| Tasks, projects, calendar, assets | The calendar is a list, with no month grid | HR, recruiters | App only | #31 |
| Tasks, projects, calendar, assets | No asset history | Managers, HR, owners | Needs server work | #31 |
| Dina chat | No attachments, voice or images | Managers, HR, owners | Needs server work | #32 |
| Dina chat | Chats cannot be renamed, pinned or grouped, and there is no temporary chat | Managers, HR, owners | Needs server work | #32 |
| Team attendance, shifts, places | Check-in settings and face setup are website only | HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | Cannot make or print the office code | HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | HR cannot confirm someone's attendance in person by scanning their code | HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | No team view of timed work | Managers, HR, owners | Needs server work | #60 |
| Finance, reports, audit | Audit has no text search or candidates tab | Owners, HR | Needs server work | #61 |
| Finance, reports, audit | No developer page. Probably stays on the website | Owners | Needs server work | #61 |
| Company settings and access | No working week, logo, teams, ownership, security, data or connection settings | Owners, HR | Needs server work | #62 |
| Hiring | No screening questions, bulk actions, import, archive or invitation resend | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | Cannot compare candidates or save a search | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | No hiring settings: contract templates, policies and hiring rules | Recruiters, HR, owners | Needs server work | #64 |
| Dina workspace and automations | Automations can be run or paused but not created or edited | HR, owners | Needs server work | #66 |
| Dina workspace and automations | No Daybook, approvals, review inbox or shared document editing | Managers, HR, owners | Needs server work | #66 |
| Dina files and knowledge | No company knowledge and no document editing | Managers, HR, owners | Needs server work | #65 |
| Dina files and knowledge | No salary certificate | HR, owners | Needs server work | #65 |

## Next-wave Account and Employee contract boundaries (source candidate)

The normalized 205-operation contract is from the published staging source. This does not
prove deployment or a native-device journey. Account contact/profile changes, device
sign-out, and document preview are existing supported operations; the next-wave source
adds fresh authorization and conflict review, scoped document link recovery, and
explicit access-safe device receipts. The profile PATCH does not carry a revision, so
a fresh-read review reduces stale overwrites; it is not an atomic server compare-and-swap.

Do not replace the following with invented screens or use an unrelated upload purpose:

| Held employee/account flow | Current contract evidence / first missing dependency |
|---|---|
| Profile photo and sign-in email change (#26) | `GET /v1/profile` and `PATCH /v1/profile` support phone, emergency contact, preferred name, home address and relationship only. `avatar` upload signing exists but no typed profile photo registration or change-login-email operation. |
| Cover while away, work timer, getting-started guide, recent activity and check-in record download (#21, #23, #26) | Current own attendance month/day and profile responses do not expose these workflows; no typed operations for cover, timer, onboarding/activity feed or attendance export. |
| Leave attachments | Signing has `leave_attachment`, but the generated `CreateLeaveRequest` has no attachment reference or registration operation: type, dates, reason, workdays and revision only. |
| Support ticket attachment (#63) | `CreateSupportTicketRequest` accepts an optional pre-signed path; current `UploadSignRequest` purposes have no support attachment purpose. Hold until an authorized support upload is supplied. |
| Notification preferences and real push (#19) | List/read and device token registration exist; no typed preferences update. Real push requires the chosen provider/device/Apple setup; do not claim it from synthetic registration. |
| MFA setup and Google/Apple login (#13, #14) | Existing typed factors/verify and email/password sign-in only; no setup/enroll or Google/Apple login exchange. Owner/platform decisions are separate. |

## Consolidated source-candidate progress (26 December)

The original 65-gap inventory and order above are the earlier audit baseline, not the current candidate's count of unfinished work. The following is a source-level update. It does not close the issue rows or establish a native, deployed, or real-account pass. The synchronized contract has 205 operations and comes from published staging source; a source snapshot is not proof that the running server exposes every operation.

| Lane / baseline gap | Implemented in this source candidate | What remains held or unverified |
|---|---|---|
| Account and Employee (#21–26, #4) | Current linked personal access; Management-first routing and limited Home/Me without personal reads; safe profile edit review, device session receipts, and bounded document preview recovery. | The Account and Employee boundaries above still apply. Real sign-in, device check-in, push, and profile edits on authorized accounts need separate evidence. |
| Management inbox / pay questions (#28) | Scoped payslip question inbox and detail, reviewed answer, same-key recovery, and question-specific notification routing. | Bank change review has no typed authoritative workflow; no real answer or notification delivery has been exercised. |
| Payroll (#30) | Reviewed add/edit/remove of exposed pay items in eligible draft runs, authorized setup read, and delivery triage on returned statuses only. | Typed atomic salary/bank/hour edit, employee exclusion and full delivery history remain missing; do not infer complete delivery from a bounded response. |
| Calendar (#31) | Native month grid and selected-day recovery on bounded month data. | Day details remain bounded too; an incomplete list is not an empty day. Real data/locale/device evidence is held. |
| Attendance administration (#60) | Typed existing-shift edit, server impact preview and paginated review, explicit confirmation, same-key retry and exact receipt. | Place deactivation, manual entry, check-in evidence review and other missing admin actions still require server contracts. |
| Company / access (#62, #29) | Company settings conflict review preserves disjoint edits; ambiguous sends use their original operation key. | Member/invite/permission/ownership flows, document access changes and other web-only settings remain held. No new grant is inferred. |
| Hiring intake / CV / stage email (#64) | Candidate intake, explicit file review/upload/open, same-key registration; stage-email request carries an explicit choice. | Stage move/email and optional role assignment are held pending exact per-application/role authority; a receipt would not prove email delivery. See `HIRING-INTAKE-REVIEW.md`. |
| Hiring scorecards, comparison and offers (#64) | Authorized template selection, role-scoped comparison of two current applications, per-application offer status read. | Saved searches, offer creation/send/sign/withdraw, interview results, role publish/restore, link editing, merge and richer comparison need real contracts or explicit authoritative affordances. See `HIRING-ROLE-COMPARISON-REVIEW.md` and `HIRING-OFFER-STATUS-REVIEW.md`. |
| Dina (#32, #65–67) | Scoped artifact library search/filter/sort and protected temporary preview; explicit personal memory center, read-only company memory, personal add/forget review and uncertain-result reconciliation. | Company knowledge/edit authority, confirmed actions/approvals, full Daybook, automation authoring and AI interview lifecycle remain held. See `DINA-NATIVE-FILES.md` and `DINA-MEMORY-CENTER.md`. |
| Finance / reports / audit (#61) | Owner selected the current web behavior: Paid payroll, with both explicit company-wide Finance and Payroll reaches and the published reports/payroll/finance features. Current Cairo month only, from the salary-visibility-aware report component; an unavailable component is never zero. Historical payroll charts require the same dual admission; Audit supports loaded-record text search, safe pagination and current-entry review. | Customer invoice/payment flows were removed from the current web; do not reintroduce them. Full server-side Audit search, export/date controls and candidate-specific audit coverage remain held. Native and real-account proof still pending. |
| Crash reports (#6) | Strictly reduced diagnostic event, no raw user/request/breadcrumb/extra payloads, and typed scoped failure metadata in the candidate. | No DSN or live vendor call in the public synthetic gate; real crash delivery and release-provider setup are separate. |

One coordinated native gate on the final reviewed exact commit must still build the generated client and all app targets, run package and AppShell tests, compile English and Arabic catalogs, retain the named synthetic screenshot allowlist, and build unsigned release. Synthetic success is not a real-phone or real-account test. Do not convert these source rows into a whole-app completion percentage.

## Different on purpose

- Billing shows the plan and invoices only, because of the store rules on payments.
- There is no sign-up in the app.
- Managers do not get the company-wide people list or colleagues' documents.
- Release notes already match the website.

## Decisions still open

- Push (#19): the server sends through Firebase, and the app has no Firebase kit. Either add that kit or have the server send straight to Apple. The app id must match on both sides, and push needs a key from the Apple account.
- Google sign-in, which brings Sign in with Apple with it (#14).
- Which management work stays on the website: imports, bank files, the developer page, the automation builder, check-in setup and advanced settings.
- Whether AI interviews belong in the app (#67).

## Not checked

- How the screens look, and the Arabic wording and right-to-left layout. Every app text does have an Arabic entry.
- Every field inside every form.
- Whether text written by the server, such as notification titles, follows the app language.
