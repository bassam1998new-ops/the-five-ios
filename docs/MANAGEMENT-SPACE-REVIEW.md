# Management Space: supported workflows and remaining server boundaries

Source wave on the reviewed 208-operation contract, with the previous People dossier and selected
manual-attendance review model as prerequisites. This does not establish an installed iPhone build,
a real signed-in device journey, or a new server deployment. Existing web permissions remain the
source of truth.

## Coherent Management workflow

- **Home and Requests:** return only the current session's exact viewer dashboard; loaded waiting
  counts are labelled as loaded, not the total across a bounded server list. The Home row carries
  its exact request kind and UUID into the already-permitted Requests route; the destination
  re-reads the current row before opening. An authenticated canonical Management leave bell URL
  opens that exact leave request in the admitted Team Leave history. A missing row is not substituted
  with a different record. Service notice URLs are ambiguous between worker and reviewer, so the
  generic list route remains; a bank notice is not a generic editable request.
- **Decisions and approvals:** a root-scoped, revision/space-bound intent owner retains only a
  typed action, ID, original request content, and idempotency key. Both existing Team Leave and
  Requests derive new actions from the fresh returned row's canDecide/canUndo. An unanswered
  original cannot be replaced by a new verdict or question from the other route; recovery checks
  that same key. Retiring a route clears its local rows/private proofs without creating another
  key, and replacing actual authority retires the shared owner. A previously confirmed decision
  is still read back. Existing per-question payslip ownership is unchanged. Existing correction
  proof is restricted to its current selected row; no new raw attendance-event media.
- **People:** the existing guarded selected-record dossier and its independent Leave/Documents
  permissions stay in place. Directory pagination consumes returned offsets, deduplicates
  displayed rows without fabricating totals, invalidates held page responses on a new query, and
  provides an honest reread if changing data made the result incomplete. Existing forms, options,
  and status edits use current local admission and the canonical generated routes; no added
  company-wide directory reach or new employee action. An edit receipt has exact org confirmation
  but no returned employee revision: this is not an atomic compare-and-swap.
- **Team Attendance:** the row opens its selected historical month instead of always jumping to
  today's month. A selected day re-reads the exact employee via the published day endpoint, checks
  date, employee and server Cairo evaluation day, and retains only the selected record. The
  published manual-entry-eligibility GET supplies only a review fact for a valid past day, not
  permission or an entry form. A revoked page or Cairo day rollover makes the last fact unavailable;
  the person can refresh. Existing week/shift/places operations retain preview and confirmation;
  lost place responses are labelled observed/read-back rather than invented confirmed receipts.
- **Settings and access:** current company fields use their existing read/conflict review and
  guarded PATCH. Access requests require the exact current returned row and canDecideHere. Extra
  confirmation and website-only decisions stay on the website. This is not a new member/role
  grant feature. No actual access decision, entry, file upload, place deletion, email, payment,
  device, face, or provider operation was performed while developing this source.

## Real server-first dependencies, not placeholder screens

| Issue | Held web capability | Exact missing dependency |
|---|---|---|
| #28 | Full setup/business/overview Home and bank change review | Existing mobile Home does not expose the web's capability-gated setup/business blocks, and a missing unread count can be returned as zero. Publish explicit per-component availability and appropriate scope. Bank requests are excluded from generic detail decisions; require the web's distinct authorized review and redaction/receipt contract. |
| #28 | Leave type management | Existing employee leave types are requestable reads, not the canonical create/default/archive/restore administration with expected version. |
| #29 | Person payroll, photos, archive, restore, end employment, bulk/import/export | Separate authorized payroll presence from salary; preserve actual web archive/status/session/removal/final-settlement version dependencies and per-row/batch results. Photo registration and export are not current typed operations. |
| #29 | Document archive/renew and complete history | Existing list/register/short-lived file cannot stand in for archive/restore/renew/revoke. Publish exact canonical actions, receipts and paging beyond the bounded list. |
| #60 | Place deactivation, manual attendance, event evidence | Existing delete is not a reversible disable. Eligibility only reviews a day; apply needs separate reviewed canonical mutation and receipt. Existing correction proof is not raw event evidence. |
| #60 | Face/method setup, printed code and in-person witness, timed work | Existing web procedures need their own authorized contract, privacy and device review. No invented QR/face or raw location request. |
| #62 | Team/member inventory, invites, role/permission and ownership/recovery settings | Canonical caller-scoped inventory first; no service-role widening. Staff invitations are distinct from employee login invitation/withdrawal, and the existing invite-release hold stays in effect. Actual grants, founder/owner safeguards and MFA are separate owner-reviewed workflows. |

Existing tests and screenshots remain separate from hosted fake-company server proof. The new
synthetic tests assert exact typed routes, original key recovery, revoked local admission, selected
person/day/rollover, and no extra mutation. Run the full module in the coordinated native gate;
Windows source validation is not native Swift/Xcode test execution.
