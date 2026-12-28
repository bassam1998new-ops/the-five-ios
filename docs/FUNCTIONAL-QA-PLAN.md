# Functional QA: public synthetic evidence and a separate hosted staging gate

Baseline: the reviewed 1d79de3 correction candidate. This is a source and test plan, not a native run or a release.

## What the current app and Mac harness actually test

Public CI launches the DEBUG in-process `PreviewServer` through the app's generated client, real session owner and UI.
Each app launch starts a new invented server state. `PreviewAccounts.organizationID` is one constant: Sample Company.
The employee, owner, lead, office and unlinked fixtures are separate synthetic accounts **in the same company**.
Their roles are not production permission rules. Eligibility comes from their synthetic authority response, the same
navigation projection and permission checks that a real connection would consume. The public native run uses no hosted
staging account, money, credential, signing identity, camera hardware or real company record.

| Functional workflow | Existing deterministic coverage | Focus added in this candidate | Still requires a hosted fake-company test |
|---|---|---|---|
| Manual sign-in and routing | MFA EN, terms AR, lead management-first, Employee-only, limited Work Space Home/Me, denied unlinked, suspended company. | One manual lead sign-in, Management → Employee → Management, load actual seed inbox, sign out, manual pure employee sign-in, old inbox/row absent and own leave quote. App-model test checks old scope navigation and network requests are rejected even after another account signs in. | Valid password/MFA with a provisioned staging account, real server terms and space grants, revoked/stale sessions, expiry and actual device privacy. |
| Leave request | EN/AR own quote, explicit confirmation and receipt, package tests cover schedule change, conflict and retries. | No duplicate flow added. | Request from Employee A, server-confirmed real ID, exact working-day calculation, no duplicate after retry; manager reads that same ID, approves, and Employee A sees the approved status. |
| Manager approval | The original `testApproveAndRejectEN` actually rejects, checks a required reason and decision notice. Package tests exercise positive decisions and authorization boundaries. | Positive approval of known seed `LV-A1F3C2`, confirm, pending inbox row disappears, read same ID from team leave Approved filter, no second approve. | Manager can decide only current granted, non-self requests. Employee and other tenant cannot decide or read it. Verify the same row across the real employee and manager sessions. |
| Payroll | Approve after figures/confirmation, put reviewed run back to draft, open own payslip PDF; package tests cover calculation, safe writes, pay items, access and replay. | No redundant UI test added. | Dedicated fake draft run: reconcile line quantities, totals and approval evidence, test stale/duplicate request, deny unauthorized salary/payroll access. No bank export, payments, real delivery or mark-paid against real records. |
| Hiring | Edit candidate, archive/restore, scorecard template/submit; package tests cover current intake/CV and role scope. | No duplicate UI test added. | Fake applicant/role, create and read exact ID, update/reload, preview a fake CV, verify denied cross-company candidate, role scope and stale edit. No real applicant, interview/send/email or external provider call. |
| Tenant isolation | Session rotation with foreign organization fails closed; permissions/link retirement and own/team scoped tests are synthetic. | Retired account cannot reenter an old Management page or send an old-scoped read. This is same-company account isolation, not multi-tenant proof. | Two independently scoped fake companies, explicit actor membership, distinct records and negative cross-company reads/writes through actual server authorization. |

There are two deliberate limits of the current preview fixture. Own leave uses the `leave` table with own row IDs;
management approvals use `approvals.leave` with different seeded IDs and shape. The positive approval test re-reads the
same management seed, **not** the employee's newly submitted request. A future shared-ledger fixture must preserve one ID
through create, list, approve/reject/request-info/reply/cancel/withdraw/record and balances, with negative tests for
self-approval and wrong scope. Do not mirror just one write and leave two contradictory histories. A two-company preview
requires partitioning every relevant preview table, replay key, storage fixture and authority payload by organization;
adding a second label alone would test nothing. These are separate fixture improvements, not evidence of live tenant RLS.

The two new UI tests use existing identifiers and do not create new screenshots. The existing 126 checkpoint names and
mandatory catalog/unsigned device Release checks are unchanged. The native runner counts authored `@Test` and
`func test…` automatically; three new tests increase the required count. No test skip, expected failure or retry is an
acceptable result. New cases are English; existing bilingual request, limited access and other journeys still run.
Arabic direct account re-entry and positive approval are still additional functional evidence to obtain.

## Hosted staging test only after safe provisioning and authorization

The real app reads its origin from the build setting `FIVE_API_BASE_URL`; it is blank in the public project. The
`AppEnvironment.live` path uses an isolated Keychain service for that origin. Public CI explicitly starts the synthetic
server, and the separate TestFlight workflow is held. No approved hosted fake-account identity, credential delivery,
protected runtime configuration or actual deployed contract has been verified by this review. Do not substitute an
invented origin or reuse a personal/production session. A connector's administrative access is not a native user login.

1. Verify the deployed staging API and generated mobile contract on the exact candidate, including current `hr_spaces`
   and individual read/write authority; record revision evidence and stop on mismatch. Confirm resource capacity and a
   no-cost Mac path before scheduling anything. Public pull-request CI must remain synthetic, including contributor code.
2. Separately provision owner-approved, clearly labelled QA-only Company A and Company B with isolated sample records.
   Define A employee-only, A hybrid manager with own employee link, A eligible unlinked staff, and B independent actor.
   Grant only the required actual staging permissions; do not alter production, current customer memberships, policies or
   credentials. Ask the staging owner if these fixtures or operations are not already approved.
3. Run one trusted, separately authorized staging session on an approved free Mac if securely available. Only use an
   owner-controlled configuration and least-privilege short-lived test credentials from approved secret storage, never repo
   content, launch arguments visible to logs, screenshots, public artifacts or unredacted XCTest failure hierarchies.
   Do not run arbitrary PR code with staging secrets; do not use a public workflow that can expose the test session. If no
   secure free execution path exists, report that blocker rather than pay or weaken access controls.
4. Execute the acceptance rows above in dependency order: sign in/role/limited-space first; unique leave request and
   approval same-ID round trip; cross-company and retired-session denies; safe draft payroll; fake candidate. Check the
   server's authorized read-back, not only a toast or a screenshot. Recheck scope after every account change, write and
   uncertain response; reuse the exact mutation key only for an identical intended retry. Keep test records isolated and
   arrange cleanup with their owner. No real emails, SMS, payroll transfers, AI providers, signing or production changes.
5. Record only a redacted per-step result: candidate and contract revision, fixture alias, allowed/denied action, matching
   opaque record evidence where safe, expected/actual state, receipt/idempotency outcome and failure classification. Keep
   full private test logs in an authorized restricted location, with no credential or personal-record payload. The public
   synthetic screenshot artifact remains only the fixed allowlist. Actual pass/fail, not a source-only result, is the gate.

A physical iPhone check for camera, face check, permissions, background, push and the oldest supported iOS remains separate.
No new GitHub Mac run or remote change is authorized by this document.
