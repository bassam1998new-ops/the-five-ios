# Payroll and business read-only review gates (#30 / #4 / #61–63)

## What this source candidate delivers

A standalone native read-only Payroll/business view model and view entry for Payroll overview, current runs, history, employees, payroll settings, customer Finance, Reports, workspace company details, subscription billing/invoices and audit. The feature reads from the scope-bound `PayrollBusinessReadProviding` seam. One current authority, scope, and request generation fences visible data; switching or revocation synchronously retires previous data and details. Individual compensation, salary, bank, private audit fields, billing checkout/payment and write actions are absent. An independent aggregate-amount grant is required, and disallowed amounts are removed before observable publication and shown as not permitted rather than unavailable. The native interface distinguishes verified zero, complete empty, partial received rows, denied and unavailable, and uses explicit source currency + integer minor units (not floating point totals).

`PayrollBusinessReviewSource` is compiled only in DEBUG, emits only synthetic records, and marks them visibly as **Sample data — not connected**. The production `PayrollBusinessReadAPI` never sends an API request; it currently returns unavailable or authentication required. The generated diagnostic candidate is internal and DEBUG-only, requires an injected transport, and cannot conform to the trusted read provider. No runtime shell wiring or authorization changes are part of this isolated candidate. Feature-local bilingual copy will join the shared catalog during integration; no change to shared components, routes or catalog in this branch.

## Exact pinned generated-contract gap (blocking all live Payroll)

The current committed OpenAPI document defines these seven GET operations, but their HTTP 200 responses contain description only, **no typed response content/schema**. The Payroll list operation also lacks query parameters. The file cannot generate a typed Payroll read model, paginated runs/employees, settings or CSV content decoder today:

- `getHrPayrollHub`
- `listHrPayrollRuns`
- `getHrPayrollRunDetail`
- `getHrPayrollRunDelivery`
- `exportHrPayrollRunCsv`
- `listHrPayrollEmployees`
- `getHrPayrollSettings`

Do not recreate a handwritten response type, URL, JSON decoder or CSV export for this missing contract. The fixture display-domain values are not claimed to match a wire schema, status list, currency policy, approval workflow, or live records. A type-safe upstream response schema with actual paging and complete/limited state, current authenticated scope/subject proof, amounts/field visibility and independently verified status/actions is required before generated reads can be enabled. Existing contract integrity remains upstream; no snapshot regeneration or export edits here.

## Other generated reads and scope

`getCompanySettings`, `getFinanceSummary`, `listReports`, `getBillingSummary`, `listBillingInvoices`, `listAuditTrail` have typed response schemas. Their existing generated shapes alone do not prove current effective data authority, recipient/organization scope for every result, complete source reads or currency truth. Company diagnostic checks the echoed organization ID and discards personal/tax/address/edit metadata. Finance diagnostic never retains any Payroll field or treats unverified counts/amounts as zero. Customer Finance is specifically invoices/payments, not Payroll or subscription billing. The current mixed Finance schema includes Payroll fields in the response body; simply hiding them after transport would not protect a Finance-only caller. A server-side customer-only response/projection is required before activating this operation for that audience. Report diagnostic retains only typed catalog metadata, not unverified counts. Billing candidates discard memo, PDF/download/checkout and unverified amounts/usage. Audit probe retains no raw action, actor, target, summary or metadata. None of these diagnostic results can become a trusted scoped snapshot, even when generated decoding succeeds. No request to a real account or deployment.

## Required activation evidence and acceptance

1. Upstream typed current platform/entitlement/space contract and canonical server row/field policies (no access inferred from titles, navigation visibility or broad role shortcuts); ensure explicit deny/revoke/expiry and same current user, organization, person and session; current server authority for every operation. Approve actual Management payroll read separately from prepare/edit, approve and mark paid, export and compensation/salary/bank access. Management Home does not grant any financial read. Team/assigned scope must not be promoted to organization read. Confirm source privacy, separation of duties, plan gates and data truth without new privileges.
2. Generated typed Payroll schema and precise bounded list+detail identities, response completeness, strict numeric/currency scale and year/period validation. Verify truly complete zero versus malformed, failed/truncated sources (unavailable); no invented net pay or aggregate. Customer Finance invoice/paid/open totals independent of Payroll amounts and workspace subscription billing. No live balance, payment, export, approval or write without separately reviewed canonical operation proof.
3. Exact private-source focused tests/typecheck, approved current staging fake-account read-only and negative team/cross-organization/revoke checks; generated API drift/normalization review; source only and no private content in public snapshots. Only after those gates, integrate the generated read adapter, feature-specific confirmed grants, and actual verified data sources; no silent activation of diagnostic or synthetic results.
4. Native combined verification: English/Arabic (including RTL, Western digits preserving source currency, Dynamic Type and VoiceOver), every read-only destination, loaded-only search/filter/reveal, list-to-detail-to-return, empty/partial/unavailable/denied, amount grant removal, same-session permission revision, sign-out/old-response isolation. Focused Swift tests authored in CoreNetwork and FeatureHR. Native build/typecheck/XCTest and live data proof are pending; no signing or release proof from this source review.
