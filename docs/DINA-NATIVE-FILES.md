# Dina native files: supported library and server-first boundaries

Source-only slice, based on exact iOS commit 7994a014. No live service, provider, signing, release, real user data or automation execution was used.

## Native file library

The current generated OpenAPI operations `listDinaArtifacts` and `downloadDinaArtifact` supply the caller's scoped rows and short-lived download links. The list includes stable ID, name, MIME type, media kind, byte count, state, run ID and creation time. The native library:

- searches the names in the returned list, filters by the returned MIME metadata and sorts by date/name; unknown MIME remains Other, not inferred from a filename or made into a fabricated folder;
- distinguishes no returned files, no matching files, a failed/stale list and unavailable files;
- keeps the existing generated download path and existing temporary protected Quick Look copy; no artifact creation, edit, sharing, export, link copying, provider call or new permission;
- only offers opening for a ready, matching row from the current successful read; refresh errors disable open, a refused scope clears the list and preview, and a late/superseded response does not write a preview file;
- preserves English/Arabic labels, native controls, text size, right-to-left environment and the existing screen accessibility identifier.

Fixture results are synthetic only. Focused Swift tests cover MIME vs misleading extension, duplicate IDs, exact search/filter/order without another server call, unavailable/stale file rejection, temporary preview cleanup, revoked link retirement, and a denied separate signed-in person. Swift/Xcode and actual device/tenant testing are not available in this isolated checkout.

## Contract census and remaining large epics

The current generated Dina contract exposes 13 operations. Current native coverage is conversations list/detail/delete, server limits, typed streaming and cancellation, personal memory add/forget, company memory read, automation list/pause, artifact list/download. The existing stream request has prompt, optional conversation ID, and locale only. There is no typed attachment, temporary-chat switch, proposal/confirm receipt, or generated provider/interview lifecycle.

These are proposed backend contract gaps, not added endpoints or grants:

| Epic | What current wire provides | Required server-first contract / authoritative behavior |
|---|---|---|
| Automation review / action | list rows with `canPause`, list `canManage`, one action enum includes pause/resume/run_now | Per-row current action rights including resume/run-now, current workflow revision/status, explicit consequences and approval requirements, immutable reviewed action, same-key replay, result state and real run ID; recheck unchanged authority at execution. No activation from generic canManage, unknown state or title. |
| Personal + company memory | all/personal/company reads, create personal/company enum, delete operation; no explicit company mutation admission | Use existing company-change confirmation rules, positive current server grant per operation and row, exact proposed text/scope, explicit approval/decline, expected revision, idempotent receipt; no saving quoted or temporary text. No title-derived permission. |
| Native conversation organization + attachments | list/detail/delete, stream prompt/conversation/locale | Server-owned title/pin/group edits and expected revision, real temporary mode that never persists history or memory, authorized scoped attachment registration/status and safe metadata, explicit typed media request and limit handling. For stream resend, server request identity/reconciliation rather than assuming a lost response means nothing ran. |
| Proposals / Daybook / review inbox | plain stream text/done, cancel, no typed proposal or Daybook API | Typed proposal ID with exact proposed action, affected records and required confirmation, current authorization/record revision, explicit confirm/cancel, idempotent verified receipt and stale refusal; signed-in scoped read/review list with deduplication, real workflow/approval status, and no model execution just to refresh. |
| Files workspace / knowledge / salary certificates | read-only artifact rows and temporary links | Exact typed current folder/record list, scoped search/paging, rename/move/trash/restore/lock/share/export rights and revisions, authorized document edits and explicit save, receipt and replay; existing signature/certificate review/confirmation/delivery rules. Do not infer folders from names or fabricate company knowledge. |
| AI interviews | no generated native operations | Preserve the existing web interview lifecycle; expose authorized setup, scheduling/sending, active status, review/transcript and outcome with real server capability/consent, limits/charges, confirmation and audit receipt. Provider invocation/real invitations require separately approved testing and must not be exercised in synthetic CI. |

All additions must use the existing authenticated generated-client/scope pipeline and approved web authority. Missing, stale, denied or unknown rights remain closed. Backend changes, real account/API work, real messages, credit consumption, providers or signing are not part of this source-only lane.

## Native and staged acceptance after integration

Retain every original AppShell XCTest and the exact 126 screenshot checkpoints, plus any integrated tests; a file library source patch does not make the app release-ready. One exact-head Swift package/unsigned simulator/release gate, strict zero failed/skipped tests, explicit evidence manifest with commit/runtime/complete capture count. File-library EN/AR/RTL and accessibility-size journeys must use the generated preview transport and assert list/search/filter/order/blocked/stale selection and no cross-scope bytes. Use only distinct fake accounts in authorized private staging later; a one-organization preview test is not multi-tenant proof.
