# Free simulator QA and release hold

The public iOS repository uses standard GitHub-hosted Mac runners. The simulator job is independent of the lint and package job, uses no Apple credentials, and performs an unsigned Debug build. It only uploads bounded synthetic screenshot evidence on this public repository with one-day retention; no paid runner or expanded storage is used.

- Each PR to `main`, and each `main` push, runs lint and package checks and independently runs unsigned simulator UI tests. The historical iOS `staging` branch is not a development target.
- The simulator job records the exact checkout/PR head, Xcode version, installed iOS runtime and simulator, and requires all seven specific XCTest methods to pass (five approved component/shell checks and two employee journey tests).
- The native job has a 75-minute ceiling for cold simulator boot, pinned dependency compilation and all seven tests; this retains the existing free standard Intel runner.
- A missing simulator, build failure, failed install or launch, zero tests, skipped tests, unexpected count, or failed test is a failed job. No passing build is treated as a passing test.
- Five foundation tests verify the running app shell, native English/Arabic product selection, status-safe scrolling, leave-balance label, and preserved multiline Dina draft with 44pt controls above the keyboard. The two additional employee tests exercise explicitly synthetic Debug-only EN/AR sign-in, typed MFA, read-only Home/Leave, language switch, foreground reset, sign-out and second-account isolation. These are in-process fixtures, not verified live HR records, live authentication or signed distribution. Issue #11 still requires the rest of the appearance, Dynamic Type, accessibility and device matrix. The minimum iOS 17 runtime requires separate coverage if absent from the runner.
- Evidence is in job logs, summary, and the bounded 12 named synthetic checkpoints (maximum 12 MiB, one-day retention; an exactly identical post-signout checkpoint is validated and deduplicated). Before increasing evidence storage, confirm the free storage allowance. Never include private backend information, real HR records, credentials, or signing material in public CI.

TestFlight is held separately. The current AppShell scheme has the production-intended identifier, so staging uploads must not proceed. The manual TestFlight workflow reports the hold even if credentials are present. Issue #2 must provide an approved dedicated staging identity, configuration, and signing setup; a separately authorized release workflow can then replace this hold. The existing archive scaffold is not active. A successful unsigned simulator check is not a TestFlight or physical-device pass. Issues #5, #11, and #40–42 remain open.

The architecture preflight checks the root workspace and every independent package
with the same SwiftPM graph command. It now prints each manifest before and after
the command, fails explicitly on a 150-second manifest timeout, and has a 12-minute
overall boundary-step cap. A timeout is a failed gate, not an omitted check.
