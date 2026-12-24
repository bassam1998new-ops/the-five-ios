# Free simulator QA and release hold

The public iOS repository uses standard GitHub-hosted Mac runners. The simulator job is independent of the lint and package job, uses no Apple credentials, and performs an unsigned Debug build. It does not upload artifacts or add metered storage.

- Each PR to staging or main, and each staging push, runs lint and package checks, and independently runs the simulator shell and approved component smoke.
- The simulator job records the exact checkout/PR head, Xcode version, installed iOS runtime and simulator, and requires all five specific XCTest methods to pass.
- The native job has a 75-minute ceiling for cold simulator boot, pinned dependency compilation and all five tests; this retains the existing free standard Intel runner.
- A missing simulator, build failure, failed install or launch, zero tests, skipped tests, unexpected count, or failed test is a failed job. No passing build is treated as a passing test.
- The AppShell root only shows its title today. Five tests verify that title in a running foreground app plus native English/Arabic product selection, the status-safe pixel strip during scrolling, the leave-balance label, and a preserved multiline Dina draft with all 44pt controls above the keyboard. Product switches and Dina messages in these fixtures are synthetic; no feature routing or signed-in HR data is verified. Issue #11 still requires the rest of the appearance, Dynamic Type, accessibility and device matrix. The minimum iOS 17 runtime requires separate coverage if absent from the runner.
- Evidence is in the job logs and summary. Before adding screenshots, confirm remaining free artifact storage, use only synthetic fixtures, and use one-day retention. Never include private backend information, real HR records, credentials, or signing material in public CI.

TestFlight is held separately. The current AppShell scheme has the production-intended identifier, so staging uploads must not proceed. The manual TestFlight workflow reports the hold even if credentials are present. Issue #2 must provide an approved dedicated staging identity, configuration, and signing setup; a separately authorized release workflow can then replace this hold. The existing archive scaffold is not active. A successful unsigned simulator check is not a TestFlight or physical-device pass. Issues #5, #11, and #40–42 remain open.

The architecture preflight checks the root workspace and every independent package
with the same SwiftPM graph command. It now prints each manifest before and after
the command, fails explicitly on a 150-second manifest timeout, and has a 12-minute
overall boundary-step cap. A timeout is a failed gate, not an omitted check.
