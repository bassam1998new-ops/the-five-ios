# Five HR in the iOS app

How the HR part of the app works, what it can do, and what still depends on the server.

## Two spaces

- **Management** opens first for anyone the server gives the management dashboard. **Employee** is the person's own space.
- A person with both can switch. A person who only has their own employment lands in Employee. A staff account with no
  employee record keeps only Home and Me.
- The app never reads a role name to decide this. The session answer lists what each section may reach, and the server
  checks every request again. A refusal takes the page away at once.

## How a page is built

1. `CoreNetwork/Features/<Area>API.swift` calls the generated client and turns the answer into checked values. A malformed
   answer is a failure, never a zero or an empty list.
2. `FeatureHR/<Area>/` holds the model and the views. Reads use `LiveLoad`; a change uses `SafeWrite` when the route takes a
   key, and `OnceWrite` or a read-back when it does not.
3. `HRFeaturePages` lists the pages that exist. A page appears only when it is built, the server's feature list has it, and
   the person may open it.
4. `CoreNetwork/Preview/` is an in-process server with invented data, compiled only into Debug builds. Tests and simulator
   journeys run the real pages, client and session against it.

## Changes are safe to repeat

- One key per action, kept across retries. A new edit gets a new key.
- Success is shown only from the server's answer. If the answer is lost, the page offers one thing: check the request,
  with the same key.
- A repeated key gets only a few stored fields back, marked as a repeat. When they are not the whole answer, the app
  says the change was saved, shows no details and reloads.
- For hiring, tasks, projects, calendar, assets and support tickets the app uses a new key on every send and never sends
  them again by itself. It reads the record or the list again and lets the person look.
- A payroll run is read again before each step. If its figures changed, nothing is sent.
- Payroll amounts are hundredths in every currency. Invoices use the currency's own smallest unit.
- Nothing personal is written to disk. Temporary files are removed when the page closes, and everything is cleared on
  sign-out or when access is lost.

## Where the contract comes from

`scripts/compose-openapi.py` takes the server's export and keeps the names the app already uses, with the committed typed
shape for operations that still answer `501 not_available`. Each operation carries `x-live`. The app asks the server which
features are on, so a page behind a 501 stays hidden in a real build. See
[OPENAPI.md](../Packages/CoreNetwork/OPENAPI.md).

## What each area needs

The server version that joins the live and draft routes answers every area below. It is not online yet, so nothing here has
been used with a real account. What the website does that the app does not is in [WEB-PARITY.md](WEB-PARITY.md).

| Area | Server | In the app |
|---|---|---|
| Sign-in, second factor, terms, devices, deletion | Written | Built, deletion also from a suspended workspace |
| Password link, appearance, screen lock | Written, or needs no server | Built. The lock is off by default |
| Leave: balances, quote, request, withdraw, history | Written | Built |
| Payslips | Written, PDF route answers 501 | Built, PDF button hidden until switched on |
| Approvals: leave and attendance corrections | Written | Built |
| Profile, notifications | Written | Built, push not connected |
| Attendance history, documents, places | Written | Built |
| People, access requests, search | Written | Built |
| Hiring | Written | Built |
| Finance summary, reports, audit | Written | Built |
| Payroll: overview, runs, steps, export, settings | Written, pay is calculated on the website | Built |
| Tasks, projects, calendar, assets | Written | Built |
| Company, billing (read only), support, what's new | Written | Built |
| Dina: chat, memory, files, automations | Written | Built. Chats are not saved by the server yet |
| Check-in with location, office code and face check | Built into the server's check-in engine | Built. Not yet compiled with Xcode or tried on a real phone |

## Face check

`Integrations/FaceCheckAWS` wraps Amazon's [`amplify-ui-swift-liveness`](https://github.com/aws-amplify/amplify-ui-swift-liveness)
(1.7.0, Apache-2.0, iOS 15 or newer). The server creates each session and sends one-time keys, which the kit takes
through its `credentialsProvider`; the app neither stores nor logs them and does not configure Amplify. Everything
else uses the `FaceChecking` protocol in `CoreContracts`, with a fake in tests and with the sample server.

## Not proved by the tests

A real account, a real server, push delivery, camera, location, a physical iPhone, signing and TestFlight.
