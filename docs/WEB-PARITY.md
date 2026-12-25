# Website and app: what is missing in the app

What people can do on the website that they cannot do in the iOS app yet. Compared on 25 December 2026 by reading the code
of both, assuming every page is switched on. No screen was run for this, so treat a missing row as "not found", not as proof.

**71 gaps: 11 before staging testing, 35 should have, 25 can wait.** 62 of them need server work first.

## How to keep this list true

- This file and the linked issues are the list. Read them before comparing the two products again.
- The pull request that closes a gap removes its row here and ticks the box in the issue.
- A new gap gets a row here and a box in the issue for its area.
- File-level evidence for server work is tracked in the private backend tracker, #2795.

"Ready" means the server already offers it or the code for it is written. "App only" needs no server change.

## Before staging testing

| Area | Gap | Who | Server | Issue |
|---|---|---|---|---|
| App settings | Two pages are switched on in the staging settings while the server still refuses them (check-in, payslip PDF). The settings answer must report them as off | Everyone | Needs server work | #18 |
| Server and contract | The app has no hosted server to talk to yet, so nothing has been tested with real sign-in | Everyone | Needs server work | #4 |
| Server and contract | The app's copy of the API contract is older than the server's. Sync it once the server version is final, then update the screens it changes | Everyone | Ready | #4 |
| Notifications | Tapping a notice about approvals, payroll, hiring, tasks or support only marks it read. It must open the right page | Managers, HR, recruiters, finance | App only | #19 |
| Notifications | Push is not connected to the phone | Everyone | Ready | #19 |
| Check-in | No check-in screen: location, office code and face check | Employees | Needs server work | #22 |
| My leave | Cannot answer HR's question on a leave request. The app sends the person to the website | Employees | Needs server work | #24 |
| Management home and approvals | Team numbers for the week and for absence must cover the team, and must not show zero when nothing was counted | Managers, HR, owners | Needs server work | #28 |
| Payroll | A run can be created but not calculated in the app | HR, finance, owners | Needs server work | #30 |
| Payroll | "Mark paid" is refused until the payment files are saved on the website. The app must say so before the person tries | HR, finance, owners | App only | #30 |
| Finance, reports, audit | Finance totals must be split by currency and period, and count only paid payroll | Finance, owners, HR | Needs server work | #61 |

## Should have

| Area | Gap | Who | Server | Issue |
|---|---|---|---|---|
| Google sign-in | People who only use Google must set a password first. Needs an owner decision, because Apple then asks for Sign in with Apple too | Everyone | Needs server work | #14 |
| Employee home | No card for today's attendance | Employees | Ready | #21 |
| My attendance | Cannot answer HR's question on a correction. The app sends the person to the website | Employees | Needs server work | #23 |
| Payslips and my documents | Cannot report a problem with a pay line | Employees | Needs server work | #25 |
| Payslips and my documents | No payslip PDF. Switched off on the server for now | Employees | Switched off | #25 |
| Payslips and my documents | Cannot set an expiry date when uploading a document | Employees, HR | Needs server work | #25 |
| Me and profile | Cannot edit preferred name, home address or the emergency contact's relationship | Employees | Needs server work | #26 |
| Me and profile | No transport, accommodation or "change my details" request | Employees, HR | Needs server work | #26 |
| Management home and approvals | The inbox holds only leave and attendance corrections. No other requests | Managers, HR, finance | Needs server work | #28 |
| Management home and approvals | Cannot ask for more information on a request | Managers, HR | Needs server work | #28 |
| Management home and approvals | HR cannot create leave for someone or undo an approval | HR, owners | Needs server work | #28 |
| Management home and approvals | No team balances, leave history by person or "who is away" | Managers, HR | Needs server work | #28 |
| People and HR documents | Cannot add an employee | HR, owners | Needs server work | #29 |
| People and HR documents | Cannot invite someone, reset their sign-in or remove access | HR, owners | Needs server work | #29 |
| People and HR documents | Editing covers phone, job title, department and status only | HR, owners | Needs server work | #29 |
| People and HR documents | HR cannot upload a document for an employee | HR, owners | Ready | #29 |
| People and HR documents | No department filter | HR, owners | Ready | #29 |
| Payroll | Cannot reopen a reviewed or approved run | HR, finance, owners | Needs server work | #30 |
| Payroll | No bonuses, deductions, advances or loans | HR, finance, owners | Needs server work | #30 |
| Payroll | Salary, bank details and pay setup are read only or missing | HR, finance, owners | Needs server work | #30 |
| Tasks, projects, calendar, assets | Cannot add or remove people on a project | Managers, HR, owners | Needs server work | #31 |
| Dina chat | Dina can answer but cannot act: no confirm step and no approvals | Managers, HR, owners, recruiters, finance | Needs server work | #32 |
| Team attendance, shifts, places | No shifts or working days | Managers, HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | Attendance shows one day only. No month view, view by person, manual entry or evidence review | Managers, HR, owners | Needs server work | #60 |
| Team attendance, shifts, places | Places can be added and listed only. No edit, switch off or map | HR, owners | Needs server work | #60 |
| Finance, reports, audit | Reports show counts only. No charts, hiring funnel or export | Managers, HR, owners, finance | Needs server work | #61 |
| Company settings and access | No members, invites, roles or permissions | Owners, HR | Needs server work | #62 |
| Company settings and access | Access requests can be sent and listed, not approved or declined | Owners, HR | Needs server work | #62 |
| Support | A support request cannot be opened, answered or given a file | Everyone | Needs server work | #63 |
| Hiring | Cannot add a candidate, or open or upload a CV | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | No candidate notes, edit, merge or archive | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | No offers or contracts | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | No scorecards or interview results | Recruiters, HR, owners | Needs server work | #64 |
| Hiring | Cannot publish a role to the careers page | Recruiters, HR, owners | Needs server work | #64 |
| AI interviews | AI interviews are missing: setup, sending, live view, review and transcript | Recruiters, HR, owners | Needs server work | #67 |

## Can wait

| Area | Gap | Who | Server | Issue |
|---|---|---|---|---|
| Sign-in | A second factor can be entered but not set up in the app | Everyone | Needs server work | #13 |
| Notifications | No notification preferences | Everyone | Needs server work | #19 |
| Employee home | No getting-started guide or recent activity | Employees | Needs server work | #21 |
| My attendance | No work timer | Employees, managers | Needs server work | #23 |
| Me and profile | No cover while away | Employees, managers | Needs server work | #26 |
| Me and profile | No photo upload, sign-in email change or check-in record download | Employees | Needs server work | #26 |
| Management home and approvals | Cannot set up leave types | HR, owners | Needs server work | #28 |
| Management home and approvals | No overview page | Owners, HR, finance | Needs server work | #28 |
| People and HR documents | Leave, pay and documents are not on the person's record, only links | HR, owners | Needs server work | #29 |
| People and HR documents | No import, bulk actions, export, archive or end of employment | HR, owners | Needs server work | #29 |
| People and HR documents | No document archive or renewal request | HR, owners | Needs server work | #29 |
| Payroll | No attendance import, unpaid days, final settlement, payslip release or bank files | HR, finance, owners | Needs server work | #30 |
| Payroll | Settings leave out bank templates, approval policy and salary privacy | Owners, HR, finance | Needs server work | #30 |
| Tasks, projects, calendar, assets | A task cannot be linked to a person or candidate | Managers, HR, recruiters | Needs server work | #31 |
| Tasks, projects, calendar, assets | The calendar is a list, with no month grid | HR, recruiters | App only | #31 |
| Tasks, projects, calendar, assets | No asset history | Managers, HR, owners | Needs server work | #31 |
| Dina chat | No attachments, voice or images | Managers, HR, owners | Needs server work | #32 |
| Team attendance, shifts, places | Check-in settings and face setup are website only | HR, owners | Needs server work | #60 |
| Finance, reports, audit | Audit has no text search or candidates tab | Owners, HR | Needs server work | #61 |
| Finance, reports, audit | No developer page. Probably stays on the website | Owners | Needs server work | #61 |
| Company settings and access | No working week, logo, teams, security, data or connection settings | Owners, HR | Needs server work | #62 |
| Hiring | No screening questions, bulk actions, import, archive or invitation resend | Recruiters, HR, owners | Needs server work | #64 |
| Dina workspace and automations | Automations can be run or paused but not created or edited | HR, owners | Needs server work | #66 |
| Dina workspace and automations | No Daybook, approvals or shared document editing | Managers, HR, owners | Needs server work | #66 |
| Dina files and knowledge | No company knowledge and no document editing | Managers, HR, owners | Needs server work | #65 |

## Different on purpose

- Billing shows the plan and invoices only, because of the store rules on payments.
- There is no sign-up in the app.
- Managers do not get the company-wide people list or colleagues' documents.
- Release notes already match the website.

## Decisions still open

- Google sign-in, which brings Sign in with Apple with it (#14).
- Which management work stays on the website: imports, bank files, the developer page, the automation builder, check-in setup and advanced settings.
- Whether AI interviews belong in the app (#67).

## Not checked

- How the screens look, and the Arabic wording and right-to-left layout. Every app text does have an Arabic entry.
- Every field inside every form.
- Whether text written by the server, such as notification titles, follows the app language.
