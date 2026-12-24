# Free simulator QA and release hold

The public iOS repository uses standard GitHub-hosted Mac runners. The simulator job is independent of the lint and package job, uses no Apple credentials, and performs an unsigned Debug build. It does not upload artifacts or add metered storage.

- Each PR to staging or main, and each staging push, runs lint and package checks, and independently runs the simulator shell smoke.
- The simulator job records the exact checkout/PR head, Xcode version, installed iOS runtime and simulator, and verifies that one specific XCTest actually passed.
- A missing simulator, build failure, failed install or launch, zero tests, skipped tests, unexpected count, or failed test is a failed job. No passing build is treated as a passing test.
- The AppShell root only shows its title today. This smoke verifies that title in a running foreground app, not design parity or feature completion. Issue #11 still requires EN/AR snapshots and accessibility QA after #9 and #10. The minimum iOS 17 runtime requires separate coverage if absent from the runner.
- Evidence is in the job logs and summary. Before adding screenshots, confirm remaining free artifact storage, use only synthetic fixtures, and use one-day retention. Never include private backend information, real HR records, credentials, or signing material in public CI.

TestFlight is held separately. The current AppShell scheme has the production-intended identifier, so staging uploads must not proceed. The manual TestFlight workflow reports the hold even if credentials are present. Issue #2 must provide an approved dedicated staging identity, configuration, and signing setup; a separately authorized release workflow can then replace this hold. The existing archive scaffold is not active. A successful unsigned simulator check is not a TestFlight or physical-device pass. Issues #5, #11, and #40–42 remain open.
