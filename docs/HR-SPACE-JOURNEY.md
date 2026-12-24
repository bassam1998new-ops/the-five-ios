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

The explicit DEBUG fixture passes only implemented management Home and employee Home, Leave,
Me routes. Management currently renders a **route-admission-only** synthetic screen; its
workforce and requests/people feature views are separate work. Linked employee Home/Leave reuse
the existing real scoped synthetic read models; shared Home/Me show only the honest unlinked
state/account controls. No fake business metrics, read data or mutation actions appear.

For each completed feature, attach a positive synthetic route grant and implemented destination
only when its actual scoped view is bound. The AppShellModel initializer accepts
`spacePolicy`, and `spaceAccessChanged: @MainActor (HRSpaceFeatureContext?) -> Void`.
In the composition factory, instantiate the feature model with the same AuthSession's narrow
authorization protocol. On a nil callback (or another space) clear the model; on a current
context, install only separately verified read/action grants for its exact scope and subject.
RootView's optional `spaceFeature` builder receives HRSpaceFeatureContext and AppShellModel;
return the actual feature view for the selected leaf. Feature callbacks invoke
`openSpaceDestination` and must not create access. Expand the fixture policy only with bound
views, and preserve its localized page labels. Do not ship a review fallback as a live module.

Two separate native XCTest definitions exercise Management-first, explicit switching, scene
retirement, linked vs employee-only data isolation, management-only, unlinked hybrid, limited
only and no-space refusal in English/Arabic. They have not yet run on macOS; the existing
employee proof's checks remain unchanged. A combined focused native run and current-source
visual review are required, plus the separately versioned, reviewed canonical server authority
contract before any live access is enabled.
