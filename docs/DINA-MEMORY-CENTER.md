# Dina Memory Center — current generated-client slice

Source baseline: iOS 55cc5864cc63af5fff08f6901160ab6b174807c3, tree
a0b653311407db280d3d303b78810b03bda323e7. This is not a live API or native
runtime claim.

## Supported operations and UI

- GET `listDinaMemories` has the documented string query scope
  `all | personal | company`. A native menu selects the exact server
  query. A different scope drops the old list before fetching; duplicate
  IDs, malformed data and a row outside the requested scope fail closed.
  Search and newest-update ordering apply only to returned rows. No
  server-wide search, fabricated knowledge, folder or paging capability.
- POST `createDinaMemory` is explicit **personal only**, with the existing
  generated idempotency key. The person reviews the entire text in a native,
  scrollable sheet. Confirmation cannot send a changed draft or an
  unloaded / stale list. The adapter accepts only a matching personal
  receipt. A lost response may check the exact same key and text. The
  feature refreshes the list; if the confirmed memory cannot be matched
  (including a replay without full receipt), it reports this honestly
  rather than synthesizing a list entry.
- DELETE `deleteDinaMemory` accepts the exact memory ID. The contract
  does **not** document an idempotency header or revision precondition for
  DELETE. Re-read the personal scope and compare the full previously
  reviewed record (including update time) before sending. An uncertain
  response locks new actions and offers a fresh GET only, never an
  automatic second DELETE. If still listed, a person must review again;
  if no longer listed, say so without attributing the original action.
  A positive matching delete receipt is followed by list readback. The
  server must still enforce current actor/tenant/record authorization;
  the client preflight is not an atomic server-side version guarantee.
- Company memories are read-only. No company grant, confirmation
  workflow, policy change, automatic memory extraction, model request,
  temporary-chat persistence, live write, or provider integration was
  added. Company knowledge/document editing, Daybook, proposal/approval
  flows, true temporary chat, attachments, automation execution and AI
  interviews remain server-first per the generated contract census in
  `docs/DINA-NATIVE-FILES.md`.

Only successful current list rows admit personal changes. Loading, empty,
no search match, unavailable, stale and denied states remain distinct;
revoked/sign-out/update-required authority retires the local list, query,
exact reviewed draft, pending actions and notice. No persisted drafts are
introduced. All new copy is EN/AR, the native review inherits the
app's layout direction, and full text wraps at larger sizes.

## Synthetic regression matrix (authored, not yet run on Mac)

| Check | Test identifiers / assertion |
|---|---|
| Exact scope and identity | `memoryScopeQueryReturnsOnlyTheRequestedOwner`, `personalMemoryIDsAreIsolatedBetweenAuthorizedPreviewPeople` (owner and office authorized; each has separate synthetic personal data; shared company fixture). |
| Malformed responses | `malformedScopedMemoryCannotBecomeAnActionableList` (duplicate/wrong scope); `memoryReceiptForDifferentTextIsNotConfirmation`. |
| Review and current authority | `privateActionsRequireFreshReadableScopeAndExactReviewedText`, `forgottenMemoryMustStillBeThePreviouslyReviewedRecord`, `revocationBetweenReviewAndForgetRetiresAllPersonalTextWithoutSending`. |
| Readback and recovery | Existing lost-add same-key test unchanged; `confirmedAdditionDoesNotPretendAFailedReadBackWasFresh`, `uncertainRemovalChecksWithoutRepeatingTheDelete` (committed / not committed). |
| Company, search and language | `companyIsASeparateReadOnlyScopeAndSearchOnlyUsesReturnedRows`, `scopedReviewKeepsLanguageDirectionAndExplicitPersonalText` (EN/AR). |
| Native flows | `ManagementJourneyUITests.testDinaMemoryCenterEN` and `testDinaMemoryCenterAR`: menu -> confirmed company row, absence of personal writes -> Personal -> exact reviewed text -> save receipt. No checkpoint added merely for count. |

Identifiers: `dina-memory-scope`, `dina-memory-row`, `dina-memory-input`,
`dina-memory-add`, `dina-memory-reviewed-text`, `dina-memory-add-confirm`,
`dina-memory-forget`, `dina-memory-forget-confirm`,
`dina-memory-forget-uncertain`, `dina-memory-forget-check`,
`dina-memory-notice`, `dina-memory-filtered-empty`; shared live-state
identifiers remain. All prior Dina journeys and existing capture checkpoints remain unchanged.

## Consolidated free Mac acceptance, not an independent trigger

- Integrate all source lanes with the coordinator, check exact final
  commit/tree, review changed source once, and verify stable remote PR
  head/base and no competing active workflow. Do not push while another
  exact run is in flight; the workflow's concurrency group cancels it.
- Preserve the existing one-job free public standard `macos-26-intel`
  workflow, 240-minute bounded job. Hosted allocation is not guaranteed.
  No paid runner, timeout increase, signing, TestFlight, provider calls, or
  real account actions. Do not trigger without the root's final approval.
- Run existing hygiene, module architecture tests and boundary check,
  checked-in OpenAPI snapshot/lock and generator regressions, CoreNetwork
  generated build, strict SwiftLint and pinned SwiftFormat, root Swift
  package suite and all 10 independent package suites; independent runs
  are redundant validation, not extra unique tests. Record actual package
  and suite totals, named failures, and zero unexplained skips.
- One full unsigned Debug build-for-testing and native simulator run:
  no QA_PART split or excluded tests; keep every prior test and the new
  integrated native functions. Record Xcode/runtime/device, compile every
  catalog EN/AR, install/launch, exact xcresult counts with 0 failed,
  skipped or expected failures. No working simulator on Windows or Linux
  is claimed. The older f27 proof (560 Swift tests, 75 native tests,
  126 checkpoints, unsigned Release) does not verify this head.
- Require all 126 existing named checkpoints (79 pages + 47 journeys)
  and any explicitly agreed additions, exact original names/no duplicates,
  complete manifest, distinct valid PNGs and correct dimensions. This
  lane adds tests, not extra required checkpoints. A missing/partial
  artifact is non-pass; do not treat an uploaded file as UI pass.
- Finish the existing unsigned Release build, privacy manifest check and
  absence of Debug preview server; blank DSN/PostHog test values, no
  real telemetry. Archive the exact final head/checkout merge SHA/run ID,
  test results and screenshots. Only a fully green exact head can be
  reviewed for the owner's conditional merge to iOS main. Real staging
  with approved fake-account roles, actual iPhone/VoiceOver, device
  push and telemetry evidence remain later, separate gates.

This source slice has not run Swift/Xcode or actual account/provider
requests. Portable source checks are not compilation or release proof.
