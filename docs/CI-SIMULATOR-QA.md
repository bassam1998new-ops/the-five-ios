# Free simulator checks and the release hold

The public repository uses GitHub's standard free Mac runners. No Apple credentials, paid runners or signing are used.
One job on one Mac runs everything for each PR to `main` and each push to `main`, because free Macs are scarce.
The UI tests and the release build also run after an earlier step fails, so one run reports every problem.

| Part, in order | What it proves |
| --- | --- |
| Lint, test, and build | Hygiene scan, module boundaries, contract integrity, SwiftLint, SwiftFormat and every package test. |
| Simulator UI tests | The tour of every page, and every journey. The app is installed on a booted iPhone simulator. Unit and UI tests run against the in-process preview server, through the real generated client. |
| Unsigned release build | The Release configuration compiles for a device, carries its privacy manifest and contains no preview server. |

Rules:

- Every `@Test` and `func test…` in `AppShell/UnitTests` and `AppShell/UITests` must run and pass. A lower count, a skip or an expected failure fails the job.
- Every string catalog in the design system must be installed with the same English and Arabic keys.
- `scripts/app_checkpoints/` names the screenshots the UI tests must deliver. A missing or duplicated picture fails the job. Pictures hold invented data only and are kept for one day.
- Never include private backend details, real HR records, credentials or signing material in public CI.

What it does not prove: a live server, a real account, push, camera or location hardware, signing, TestFlight or a physical iPhone. The oldest supported system, iOS 17, needs its own run when the runner image has no iOS 17 simulator.

TestFlight is held. The manual workflow reports the hold even if credentials are present. It needs an approved staging identity, configuration and signing setup first.

The architecture check prints each manifest before and after its command, fails on a 150-second manifest timeout and has a 12-minute cap. A timeout is a failure, not an omitted check.
