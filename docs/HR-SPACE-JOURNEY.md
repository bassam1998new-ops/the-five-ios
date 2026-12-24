# Two-space shell: synthetic integration review

This is the native platform/access review, not a live entitlement adapter or a completed
feature catalog. The existing employee-journey fixture and release launch path are unchanged.
The separate DEBUG launch flag is `--hr-space-journey-fixture`; it uses only an in-memory
session service, explicit sample identity/context matches, and in-process employee reads.
Release configuration cannot instantiate the space review composition, even if a fixture
policy is supplied: the generated live session authority remains untyped and denied.

The sample identities have the variants employee, management, linked, limited, work and denied.
They cover employee-only, management-only, linked hybrid, explicitly unlinked hybrid, limited
Work Space only, and no granted space. Their local test sign-ins have no network, messages,
Keychain credential, real account or database involvement. The existing employee fixture
continues to exercise its own sign-in and MFA path.

## Native route ownership

- The existing AppShellModel observes AuthSession and owns foreground admission and its one
  current EntitlementStore. HRSpaceComposition is only navigation/presentation substate, has
  no authority source, and cannot be mounted in the live configuration.
- A positively admitted Management dashboard lands first. A linked hybrid may explicitly
  switch into Employee Space; an explicitly eligible unlinked person may enter only shared
  Work Space Home and Me. Single-space accounts get no switch. A direct route cannot switch
  spaces and any unverified external link is refused.
- The existing approved product switcher remains separate. The synthetic fixture grants only
  HR, so its product wordmark is static. Employee tabs are Home, Attendance, Payslips, Leave,
  Me; documents/check-in belong to Home. Management tabs are Home, People, Hiring, Payroll, More.
  Only groups with granted and implemented destinations appear. Multiple implemented, permitted
  leaves in a group use a native page menu or a feature's explicit navigation; no automatic
  overflow, fake destinations, or empty More. Future combined native images must review the
  grouped tabs and More behavior with actual feature implementations before sign-off.
- HRSpaceComposition clears the existing EmployeeReadModel and invokes the synchronous
  `spaceAccessChanged(nil)` retirement hook before publishing a new space epoch, and on
  sign-out, background, scope change, any authority revision, or expiry. A linked employee's
  Home/Leave models require independent read grants and the verified own employee identifier;
  Management and limited Work Space never install that model. A granted Home route alone
  does not establish organization-wide pulse access or any management data permission.
- The shell mounts only the selected route with a fresh, same-store HRSpaceFeatureContext.
  Its scope, authorityRevision, navigationEpoch, destination and optional verified employee
  identity/organization pulse fact are display leases, not bearer credentials or data grants.
  The caller can recheck the current actor and lease after an await via
  `AppShellModel.isCurrentSpaceContext`. Each feature also fences its own request revisions
  and exact subject and retires independent model data on the callback. No feature should retain
  a second entitlement store or authorize from the selected screen/role.

## Feature binding contract

The combined fixture now binds actual read-only feature views, not route-proof placeholders:
Management Dashboard/My Day, Requests and People; Projects, Tasks, Calendar, Assets, Roles and
Candidates; Payroll overview, employees, runs, history and settings, Finance, Reports, Audit, Company
Settings; Dina read history/thread/artifact metadata/approval records; linked own Employee Home, Leave,
Attendance, issued Payslips, document metadata and Me. Billing is an independently granted read-only
feature-local link under Company Settings for one explicit synthetic account, not a top-level route.
Its own model is admitted only after the current Settings lease is rechecked and retires on Back,
scope or authority change. Limited Work Space Home shows the honest unlinked state and Me uses
explicit account-only profile access; no employee records are loaded. Hiring Pipeline, management
modules without implemented sources, personal Check-In actions, automation execution, mutation,
checkout/payment and live AI remain held. These are review fixtures, not complete live feature parity.

A retained HRSpaceJourneyRuntime owns the exact shell and feature composition for the same
in-process AuthSession. Explicit fixture read plans produce separate typed grants and route visibility:
Management membership alone does not authorize all features; the limited management account only
gets its authorized Home/My Day. Linked and management-only fixtures receive separately specified
work tools, payroll and Dina reads, with different aggregate amount and approval visibility.
The employee account's profile grant and own employment identity are independent of the space label.
An implemented leaf is visible only when the exact fixture plan admits it. Feature entry chooses the
actual read-only view and refuses a mismatched or retired context.

The AppShellModel initializer accepts spacePolicy and
spaceAccessChanged: @MainActor (HRSpaceFeatureContext?) -> Void. Each new admitted lease
synchronously retires all previous lane models before configuring the selected model with its
independent read grants and exact scope. The existing EmployeeReadModel also retires when leaving
Employee Space. Feature callbacks invoke openSpaceDestination and must not create access. Current
locale is passed to each native feature; localized synthetic data sources are re-admitted on language
change without a live request. The shared route builder is retained with the same shell so SwiftUI
body updates cannot attach the models of a second synthetic session.

Three separate native XCTest definitions exercise actual Management-first Dashboard/Requests/People,
grouped Hiring, Payroll, Business, Billing return and Dina routes; explicit switching, scene retirement,
linked vs employee-only records and actual own Attendance/Payslips/Documents/Me; management-only,
unlinked hybrid, limited only and no-space refusal in English/Arabic. They have not yet run on macOS;
the existing employee proof's checks remain unchanged. A combined focused native run and
current-source visual review are required, plus the separately versioned, reviewed canonical server
authority contract before any live access is enabled.
