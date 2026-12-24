import CoreContracts
@testable import CoreEntitlements
import Foundation
import Testing

struct HRSpaceNavigationTests {
    private let managementHome = HRSpaceDestination.management(.home)
    private let people = HRSpaceDestination.management(.people)
    private let employeeHome = HRSpaceDestination.employee(.home)
    private let leave = HRSpaceDestination.employee(.leave)
    private let me = HRSpaceDestination.employee(.me)
    private let employeeID = UUID()

    @Test func legacyProductCapabilitiesAndUnconfiguredPolicyNeverAdmitSpaces() throws {
        var legacyStore = EntitlementStore()
        let scope = fixtureEntitlementScope()
        legacyStore.setScope(scope)
        let pending = legacyStore.beginRefresh()
        let ticket = try #require(pending)
        let accepted = legacyStore.accept(fixtureEntitlementSnapshot(scope), for: ticket, at: fixtureNow)
        #expect(accepted)
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: legacyStore, at: fixtureNow)
        #expect(!admitted)
        #expect(navigation.availableSpaces(in: legacyStore, at: fixtureNow).isEmpty)

        let allowedStore = try makeStore(grants: [management(), employee()])
        var disabled = HRSpaceNavigation()
        let disabledAdmission = disabled.admit(from: allowedStore, at: fixtureNow)
        #expect(!disabledAdmission)
        #expect(disabled.visibleDestination(in: allowedStore, at: fixtureNow) == nil)
    }

    @Test func dualEligibleStartsManagementAndExplicitSwitchClearsRouteEpoch() throws {
        let store = try makeStore(grants: [employee(), management()])
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        #expect(navigation.availableSpaces(in: store, at: fixtureNow) == [.management, .employee])
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
        #expect(navigation.canSwitchSpace(in: store, at: fixtureNow))
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == nil)
        let forbiddenLink = navigation.open(leave, in: store, at: fixtureNow)
        #expect(!forbiddenLink)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
        #expect(navigation.refusedDestination)
        let opened = navigation.open(people, in: store, at: fixtureNow)
        #expect(opened)
        let oldEpoch = navigation.navigationEpoch
        let switched = navigation.select(space: .employee, in: store, at: fixtureNow)
        #expect(switched)
        #expect(navigation.navigationEpoch != oldEpoch)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == employeeHome)
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == employeeID)
        #expect(navigation.ownEmployeeID(for: employeeHome, in: store, at: fixtureNow) == nil)
        #expect(navigation.availableDestinations(in: store, space: .employee, at: fixtureNow) == [
            employeeHome,
            leave,
            me,
        ])
        let personal = navigation.open(leave, in: store, at: fixtureNow)
        #expect(personal)
        let previousEpoch = navigation.navigationEpoch
        let returned = navigation.select(space: .management, in: store, at: fixtureNow)
        #expect(returned)
        #expect(navigation.navigationEpoch != previousEpoch)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == nil)
    }

    @Test func eachChangedDestinationRetiresOldLeaseEvenWhenReturningToSameRoute() throws {
        let store = try makeStore(grants: [employee()])
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        let firstHomeEpoch = navigation.navigationEpoch
        let sameRoute = navigation.open(employeeHome, in: store, at: fixtureNow)
        #expect(sameRoute)
        #expect(navigation.navigationEpoch == firstHomeEpoch)
        let deniedRoute = navigation.open(people, in: store, at: fixtureNow)
        #expect(!deniedRoute)
        #expect(navigation.navigationEpoch == firstHomeEpoch)
        let openedLeave = navigation.open(leave, in: store, at: fixtureNow)
        #expect(openedLeave)
        let leaveEpoch = navigation.navigationEpoch
        #expect(leaveEpoch != firstHomeEpoch)
        let returnedHome = navigation.open(employeeHome, in: store, at: fixtureNow)
        #expect(returnedHome)
        #expect(navigation.navigationEpoch != firstHomeEpoch)
        #expect(navigation.navigationEpoch != leaveEpoch)
    }

    @Test func employeeOnlyAndManagementOnlyNeverExposeSwitchToDeniedSpace() throws {
        let employeeStore = try makeStore(grants: [
            employee(), HRSpaceGrant(space: .management, access: .denied),
        ])
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let employeeAdmitted = navigation.admit(from: employeeStore, at: fixtureNow)
        #expect(employeeAdmitted)
        #expect(navigation.visibleDestination(in: employeeStore, at: fixtureNow) == employeeHome)
        #expect(!navigation.canSwitchSpace(in: employeeStore, at: fixtureNow))
        let managementRefused = navigation.select(space: .management, in: employeeStore, at: fixtureNow)
        #expect(!managementRefused)

        let managementStore = try makeStore(grants: [
            management(), HRSpaceGrant(space: .employee, access: .unknown),
        ])
        let managementAdmitted = navigation.admit(from: managementStore, at: fixtureNow)
        #expect(managementAdmitted)
        #expect(navigation.visibleDestination(in: managementStore, at: fixtureNow) == managementHome)
        #expect(!navigation.canSwitchSpace(in: managementStore, at: fixtureNow))
        let employeeRefused = navigation.select(space: .employee, in: managementStore, at: fixtureNow)
        #expect(!employeeRefused)
    }

    @Test func managementSectionWithoutActualDashboardDoesNotAdmitManagement() throws {
        let store = try makeStore(grants: [
            HRSpaceGrant(space: .management, access: .granted, destinations: [people]),
            employee(),
        ])
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == employeeHome)
        #expect(!navigation.canSwitchSpace(in: store, at: fixtureNow))
        #expect(navigation.availableDestinations(in: store, space: .management, at: fixtureNow).isEmpty)

        let allowedStore = try makeStore(grants: [management()])
        var unimplemented = HRSpaceNavigation(policy: HRSpaceRoutingPolicy(implementedRoutes: [people]))
        let unavailable = unimplemented.admit(from: allowedStore, at: fixtureNow)
        #expect(!unavailable)
    }

    @Test func explicitlyEligibleLimitedWorkSpaceIsHomeAndMeOnly() throws {
        let unlinked = HRSpaceGrant(
            space: .employee, access: .granted,
            destinations: [employeeHome, me, leave, .employee(.payslips), .employee(.checkIn)],
            employeeIdentity: .unlinked
        )
        let store = try makeStore(grants: [management(), unlinked])
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
        #expect(navigation.canSwitchSpace(in: store, at: fixtureNow))
        let switched = navigation.select(space: .employee, in: store, at: fixtureNow)
        #expect(switched)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == employeeHome)
        #expect(navigation.availableDestinations(in: store, space: .employee, at: fixtureNow) == [employeeHome, me])
        let personalRefused = navigation.open(leave, in: store, at: fixtureNow)
        #expect(!personalRefused)
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == nil)
        #expect(!navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))

        let limitedOnly = try makeStore(grants: [unlinked])
        let limitedAdmission = navigation.admit(from: limitedOnly, at: fixtureNow)
        #expect(limitedAdmission)
        #expect(navigation.visibleDestination(in: limitedOnly, at: fixtureNow) == employeeHome)
        #expect(!navigation.canSwitchSpace(in: limitedOnly, at: fixtureNow))

        let managementOnly = try makeStore(grants: [management()])
        let managementAdmission = navigation.admit(from: managementOnly, at: fixtureNow)
        #expect(managementAdmission)
        #expect(!navigation.canSwitchSpace(in: managementOnly, at: fixtureNow))

        let unknownStore = try makeStore(grants: [
            HRSpaceGrant(space: .employee, access: .granted, destinations: [employeeHome, me]),
        ])
        let unknownAdmission = navigation.admit(from: unknownStore, at: fixtureNow)
        #expect(!unknownAdmission)

        let noSharedGrant = try makeStore(grants: [
            HRSpaceGrant(space: .employee, access: .granted, destinations: [leave], employeeIdentity: .unlinked),
        ])
        let noSharedAdmission = navigation.admit(from: noSharedGrant, at: fixtureNow)
        #expect(!noSharedAdmission)
    }

    @Test func organizationPulseHasIndependentPositiveScopeEvenInLimitedWorkSpace() throws {
        let scope = fixtureEntitlementScope()
        let denied = HRSpaceGrant(
            space: .employee, access: .granted, destinations: [employeeHome, me],
            employeeIdentity: .unlinked, organizationPulseAccess: .denied
        )
        var store = try makeStore(grants: [management(), denied], scope: scope)
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        let switched = navigation.select(space: .employee, in: store, at: fixtureNow)
        #expect(switched)
        #expect(!navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))

        let verified = HRSpaceGrant(
            space: .employee, access: .granted, destinations: [employeeHome, me],
            employeeIdentity: .unlinked, organizationPulseAccess: .verifiedOrganization
        )
        let pending = store.beginRefresh()
        let ticket = try #require(pending)
        let accepted = store.accept(snapshot(scope, grants: [verified]), for: ticket, at: fixtureNow)
        #expect(accepted)
        #expect(!navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))
        let fresh = navigation.admit(from: store, at: fixtureNow)
        #expect(fresh)
        #expect(navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == nil)
        let openedMe = navigation.open(me, in: store, at: fixtureNow)
        #expect(openedMe)
        #expect(!navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))
        let reopenedHome = navigation.open(employeeHome, in: store, at: fixtureNow)
        #expect(reopenedHome)
        #expect(navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))

        store.invalidate()
        #expect(!navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: fixtureNow))
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
    }

    @Test func revocationAndSameIdentityRefreshFenceOldSelectionAndSubject() throws {
        let scope = fixtureEntitlementScope()
        var store = try makeStore(grants: [management(), employee()], scope: scope)
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        let switched = navigation.select(space: .employee, in: store, at: fixtureNow)
        #expect(switched)
        let opened = navigation.open(leave, in: store, at: fixtureNow)
        #expect(opened)
        let oldEpoch = navigation.navigationEpoch
        let oldRevision = store.authorityRevision

        let first = store.beginRefresh()
        let obsolete = try #require(first)
        #expect(store.authorityRevision == nil)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == nil)
        let second = store.beginRefresh()
        let latest = try #require(second)
        let stale = store.accept(snapshot(scope, grants: [employee(), management()]), for: obsolete, at: fixtureNow)
        #expect(!stale)
        let accepted = store.accept(snapshot(scope, grants: [management()]), for: latest, at: fixtureNow)
        #expect(accepted)
        #expect(store.authorityRevision != oldRevision)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
        let lateOpen = navigation.open(leave, in: store, at: fixtureNow)
        #expect(!lateOpen)
        let readmitted = navigation.admit(from: store, at: fixtureNow)
        #expect(readmitted)
        #expect(navigation.navigationEpoch != oldEpoch)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
        #expect(!navigation.canSwitchSpace(in: store, at: fixtureNow))
    }
}

extension HRSpaceNavigationTests {
    @Test func tenantSwitchExpiryAndSignOutNeverReuseAnOldNavigationBinding() throws {
        let scope = fixtureEntitlementScope(organization: "fixture-first")
        var store = try makeStore(grants: [employee()], scope: scope)
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        let opened = navigation.open(leave, in: store, at: fixtureNow)
        #expect(opened)
        let oldEpoch = navigation.navigationEpoch
        let expired = fixtureNow.addingTimeInterval(60)
        #expect(navigation.visibleDestination(in: store, at: expired) == nil)
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: expired) == nil)
        let expiryApplied = store.expire(at: expired)
        #expect(expiryApplied)
        #expect(store.authorityRevision == nil)
        let retired = navigation.admit(from: store, at: expired)
        #expect(!retired)
        #expect(navigation.navigationEpoch != oldEpoch)

        let other = fixtureEntitlementScope(organization: "fixture-second")
        store.setScope(other)
        let pending = store.beginRefresh()
        let ticket = try #require(pending)
        let foreign = store.accept(snapshot(scope, grants: [employee()]), for: ticket, at: fixtureNow)
        #expect(!foreign)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
        let nextPending = store.beginRefresh()
        let next = try #require(nextPending)
        let accepted = store.accept(snapshot(other, grants: [management()]), for: next, at: fixtureNow)
        #expect(accepted)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
        let readmitted = navigation.admit(from: store, at: fixtureNow)
        #expect(readmitted)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
        #expect(navigation.ownEmployeeID(for: leave, in: store, at: fixtureNow) == nil)
        store.setScope(nil)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
        #expect(navigation.availableSpaces(in: store, at: fixtureNow).isEmpty)
        let signedOut = navigation.admit(from: store, at: fixtureNow)
        #expect(!signedOut)
    }

    @Test func identicalAcceptedSnapshotStillRequiresFreshNavigationAdmission() throws {
        let scope = fixtureEntitlementScope()
        let grants = [management(), employee()]
        var store = try makeStore(grants: grants, scope: scope)
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: store, at: fixtureNow)
        #expect(admitted)
        let switched = navigation.select(space: .employee, in: store, at: fixtureNow)
        #expect(switched)
        let revision = store.authorityRevision
        let epoch = navigation.navigationEpoch
        let pending = store.beginRefresh()
        let ticket = try #require(pending)
        let accepted = store.accept(snapshot(scope, grants: grants), for: ticket, at: fixtureNow)
        #expect(accepted)
        #expect(store.authorityRevision != revision)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == nil)
        let readmitted = navigation.admit(from: store, at: fixtureNow)
        #expect(readmitted)
        #expect(navigation.navigationEpoch != epoch)
        #expect(navigation.visibleDestination(in: store, at: fixtureNow) == managementHome)
    }

    @Test func unknownNeitherAndMalformedSpaceGrantsFailClosed() throws {
        let scope = fixtureEntitlementScope()
        let invalidGrants = [
            [management(), management()],
            [HRSpaceGrant(space: .management, access: .granted, destinations: [employeeHome])],
            [HRSpaceGrant(space: .employee, access: .denied, destinations: [leave])],
            [HRSpaceGrant(space: .employee, access: .granted, destinations: [me],
                          employeeIdentity: .unlinked, organizationPulseAccess: .verifiedOrganization)],
            [HRSpaceGrant(space: .management, access: .granted, destinations: [managementHome],
                          employeeIdentity: .linked(employeeID: employeeID))],
        ]
        for grants in invalidGrants {
            let authority = snapshot(scope, grants: grants)
            #expect(!authority.isValid(at: fixtureNow))
            var store = EntitlementStore()
            store.setScope(scope)
            let pending = store.beginRefresh()
            let ticket = try #require(pending)
            let accepted = store.accept(authority, for: ticket, at: fixtureNow)
            #expect(!accepted)
            #expect(store.authorityRevision == nil)
            var navigation = HRSpaceNavigation(policy: allRoutes())
            let admitted = navigation.admit(from: store, at: fixtureNow)
            #expect(!admitted)
        }
        let deniedStore = try makeStore(grants: [
            HRSpaceGrant(space: .management, access: .unknown),
            HRSpaceGrant(space: .employee, access: .denied),
        ])
        var navigation = HRSpaceNavigation(policy: allRoutes())
        let admitted = navigation.admit(from: deniedStore, at: fixtureNow)
        #expect(!admitted)
        let hiddenStore = try makeStore(grants: [management(), employee()], product: .hidden)
        let hidden = navigation.admit(from: hiddenStore, at: fixtureNow)
        #expect(!hidden)
    }
}

private extension HRSpaceNavigationTests {
    func allRoutes() -> HRSpaceRoutingPolicy {
        HRSpaceRoutingPolicy(
            implementedRoutes: Set(HRSpaceDestination.ordered(for: .management) + HRSpaceDestination
                .ordered(for: .employee))
        )
    }

    func management() -> HRSpaceGrant {
        HRSpaceGrant(space: .management, access: .granted, destinations: [managementHome, people])
    }

    func employee() -> HRSpaceGrant {
        HRSpaceGrant(
            space: .employee, access: .granted, destinations: [employeeHome, leave, me],
            employeeIdentity: .linked(employeeID: employeeID)
        )
    }

    func snapshot(
        _ scope: EntitlementScope,
        grants: [HRSpaceGrant],
        product: ProductVisibility = .enabled
    ) -> EntitlementSession {
        EntitlementSession(
            scope: scope, validUntil: fixtureNow.addingTimeInterval(60),
            products: [.init(product: .hr, visibility: product)], capabilities: [],
            hrSpaceGrants: grants
        )
    }

    func makeStore(
        grants: [HRSpaceGrant],
        scope: EntitlementScope = fixtureEntitlementScope(),
        product: ProductVisibility = .enabled
    ) throws -> EntitlementStore {
        var store = EntitlementStore()
        store.setScope(scope)
        let pending = store.beginRefresh()
        let ticket = try #require(pending)
        let accepted = store.accept(snapshot(scope, grants: grants, product: product), for: ticket, at: fixtureNow)
        try #require(accepted)
        return store
    }
}
