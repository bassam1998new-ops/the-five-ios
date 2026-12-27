# Business module: native review boundary

This source candidate covers the existing typed Business operations from the 205-operation
snapshot and the published 208-operation update. All 33 relevant operation descriptors
are unchanged: Payroll (16), Finance (1), Billing (3), Company (2), Reports (2),
Audit (1), Support (4), and Access Requests (4). There is no new Business endpoint.

## Current-contract client work

- The independently reviewed Billing invoice-history/PDF work stays read-only; no plan
  purchase, checkout link, provider, or payment command is added.
- Company details, the report catalogue and charts, paid-payroll Finance, Audit and
  Support use their existing generated calls under the original page's current scope
  and feature lifetime. The package-local guard fences credential preparation, dispatch
  and the returned answer. Retirement clears records, drafts, selected case contents,
  review state, and owned temporary copies. A stale page cannot sign another page out.
- Company edit review still sends only supported modified fields and the server's version.
  Currency, financial year and email-sender workflow fields remain held. Wire reads and
  receipts now require the exact scoped organization and valid version timestamp.
- Support details require both the selected case identifier and the returned reporter to
  match the current signed-in account. A failed own-case request does not render a cached
  case body. List pagination counts consumed rows, and a changed all-company read grant
  cannot append old records. Existing once-only create and reviewed same-key reply
  semantics stay separate. No attachment-purpose grant is inferred.
- Audit filters and text search cover only returned rows. Unavailable, denied, wrong-page,
  and incomplete answers are never described as an empty full history.
- Reports retain the independently scoped paid-payroll component only under the existing
  dual Finance/Payroll admission. Hiring export policy is advisory, not permission and
  not an export action. An absent/unavailable report count isn't zero.
- Payroll keeps the existing run, roster, settings, pay-item and delivery screens and
  actions. A current lease owns the original command keys/drafts; retirement invalidates
  them irreversibly and does not send another write. No new approval, pay, salary-read or
  export permission is asserted. Run readback preserves the published input and calculation
  revisions; the local review fingerprint now includes individual line identity and totals.
  List pagination refuses wrong ranges, overlapping or inconsistent totals. A private
  existing CSV copy is removed by its owning page, not another page's share. No additional
  export action is introduced.

## Held Web-parity work

- **#30**: Canonical server salary visibility and read/edit/review/approve/pay policy must
  be settled before declaring payroll money workflows ready. A client guard cannot prove
  completeness of server-side bounded or failed aggregation. Preserve denied/unavailable
  distinct from verified zero. Profile salary or bank editing, exclusion, hours/overtime,
  unpaid-day and attendance imports, review policies, two-person/payment handoff, payslip
  release/resend, paid-run correction, and bank/export files need typed server workflows
  reusing the existing authority and atomic input revisions. No client-invented path,
  new grant, calculation, payment, export or delivery-provider action is authorized here.
- **#61**: Finance stays the current paid-payroll surface, distinct from subscription
  billing. Date ranges, complete report exports and full server Audit/candidate search
  need their own truthful contracts. No customer AR or payment workflow is introduced.
- **#62**: Workspace member/invite/permission, role and ownership operations need canonical
  server inventory and action authority. Existing access requests are unchanged; do not
  infer a new grant or implement a role-name bridge. The independently held People lane
  retains ownership of person-specific documents/access work.
- **#63**: Support attachments require the proper authorized upload and registration
  contract, not an existing avatar/document signing purpose. This candidate adds no upload.

## Evidence

The added synthetic tests exercise synchronous retirement, old-page no-wire rejection,
late original successful read refusal, same-scope replacement isolation, and malformed
or wrong-reporter support responses. They are source tests, not a real company or device
run. The integrated pinned SwiftFormat/SwiftLint, generated-client package test, native
English/Arabic functional journey and unsigned Release build still need the single
approved Mac gate. Do not represent this client milestone as complete website parity
or live salary/provider functionality.
