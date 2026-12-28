# Dina native current-contract milestone

This is separately reviewed future source, not PR #69 runtime proof. The exact
published 208-operation phone contract adds no Dina path or schema relative to
the 205-operation gate. It still offers thirteen operations across streams,
conversations, limits, memory, attachments and automations.

## What the native module does now

- One native Dina hub exposes current returned chats, personal/read-only company
  memory, attachments, and the separately admitted automation page. Search is
  local to returned chats. The latest-50 chat and 200-message server bounds
  remain visible when full, not invented pagination or full history.
- Every feature model registers the root's route retirement and fences all
  requests against its current local admission using the existing authenticated
  client. Retirement synchronously retires lists, chat stream/task, draft,
  private memory review, pending action metadata and file preview. A late
  response cannot publish into a retired page or retry a locally closed request.
- SSE accepts one meta frame for one run and expected conversation; matching
  run identity is required on every known delta, done and error. Unknown
  frame names cannot become actions. Server cancellation is confirmed only by
  same-run positive response. A stopped screen with no known run, lost answer
  or refusal stays explicitly uncertain. A second send is explicit, warns of
  duplicates and possible allowance use, and never happens automatically.
- Chat archive reads the exact reviewed full record before DELETE and confirms
  only the matching positive receipt. This endpoint has no documented
  idempotency/version header. A lost response offers one exact ID GET, never a
  repeated DELETE. Absence from the latest-50 list does not prove archive.
- Personal memory explicitly sends kind=context, scope=personal; the backend
  forces summary sensitivity. Positive receipt verifies scope, full exact text,
  kind, sensitivity, identity and valid date ordering; fresh readback matches
  substantive values without assuming POST and database GET timestamps equal.
  Company memory remains read-only and no company knowledge editing is implied.
- Existing attachment list is not the canonical editable Files library. Open
  only an exact returned, accepted/extracting/extracted, bounded recognized type.
  The default ambiguous ready state is not accepted. Re-read list before link
  and after bytes; exact ID/name/MIME/positive expiry, storage content type,
  content-length when present, exact declared bytes, and conservative signature
  precede the private Quick Look copy. The app does not reuse a link, expose
  credentials, claim scanning beyond server status, or publish a file. Background
  and route retirement delete the copy and invalidate its in-flight ticket.
- Automations positively require a fresh returned active row with canManage and
  canPause; compare the whole reviewed definition with its updatedAt, retain
  exact key and review across uncertain response, and verify action/id/paused/
  null runId receipt. A fresh paused state without a receipt is observed rather
  than attributed. Repeat same key only if exact original active row is still
  admitted. The server rejects resume/run-now; neither is exposed. A fresh
  readback is not atomic version fencing over the user-reviewed row.

## Remaining canonical server-first epic (not client skeletons)

The exact current phone implementation of `services/api/src/dina-routes.ts`
blob `16d66e5511d437ac6c789a6333d103b4e00521d7` is not the canonical web Dina
orchestrator. Its stream best-effort creates ai_chats, calls the current prompt
alone, emits messageId:null, and does not persist conversation messages or
assemble canonical permissions/tools/history. The plan/usage summary endpoint
is not proof the stream enforces entitlement or metering. Do not report complete
live chat parity or invoke providers to disguise this missing functionality.

The web's existing canonical engine/readers must be exposed through a reviewed
and published standalone API contract, with existing actor/tenant/current
authority and no new privileges:

1. Canonical conversation orchestration: real persisted run, turn and request
   identities, cancellation and replay, stored conversation context, plan and
   capability checks, temporary nonpersisted mode, explicit attachment intake,
   title/pin/group actions, and typed confirmation/receipt.
2. Company knowledge and explicit company-memory proposal, review, decline,
   authorization recheck and versioned confirmation; personal instruction
   interpretation uses canonical existing memory rules.
3. Daybook / Needs You / review and approval inbox use the existing permission-
   filtered deduplicated canonical V2 readers and exact pending decisions. No
   model call is required simply to refresh a card.
4. True saved Files library and protected workbook/document operations:
   folder, search/paging, rename/move/trash/restore/share/lock, export policy,
   revisioned content edits, signature/certificate confirmation and delivery.
5. Automation builder, preview, server definition revision, current per-action
   capability and run history; authoring/resume/run remain held here.
6. AI interviews: canonical authorized setup, consent, schedule/send, active
   state, live and review/transcript/outcome, credits and exact receipts. No
   real invitation or provider call in synthetic/free CI.

Historical cookie-backed Next mobile wrappers for Dina summary, knowledge,
files, daybook and automations are not in the published standalone contract.
Reuse the canonical services after contract/owner review; do not silently add
cookie/API bypass or fabricate rows. Existing Hiring interviews are not the
AI interview lifecycle.

## One validation gate

The authored transport/model tests include exact SSE sequencing, scope and
false envelopes, current record/archive receipt vs status, personal memory
receipt/readback, full automation review and recovery, exact attachment metadata
and bytes, and common retirement during streaming with all four models loaded.
They are synthetic only. Keep all existing AppShell native tests/screenshots,
English/Arabic RTL and accessibility; run the consolidated portable and exact
free Mac gate once on the complete combined candidate. Actual device/API
behavior and private staging account proof remain distinct. The separately
reviewed hosted personal-memory test is not run here. No model/provider,
real messages, credit consumption, security changes or new API endpoint.
