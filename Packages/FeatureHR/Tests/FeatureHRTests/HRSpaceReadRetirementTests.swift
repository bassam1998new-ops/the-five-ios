import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

/// Uses the actual space router, shared authority store and session/read owners.
/// The shell's same-transaction retirement seam is applied explicitly here;
/// native integration must separately prove that the coordinator calls it.
@MainActor
struct HRSpaceReadRetirementTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let managementHome = HRSpaceDestination.management(.home)
    private let employeeHome = HRSpaceDestination.employee(.home)
    private let employeeLeave = HRSpaceDestination.employee(.leave)
    private let employeeMe = HRSpaceDestination.employee(.me)

    @Test func sameSessionSpaceSwitchRetiresOwnLeaveAndRejectsLateRows() async throws {
        let (session, scope) = try await makeSession()
        let api = AcceptanceReadService()
        let model = EmployeeReadModel(api: api, authorization: session)
        let employeeID = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        let (store, admittedNavigation) = try makeHybridAuthority(scope, employeeID: employeeID)
        var navigation = admittedNavigation
        #expect(navigation.visibleDestination(in: store, at: now) == managementHome)
        #expect(navigation.ownEmployeeID(for: employeeLeave, in: store, at: now) == nil)

        let subject = enterOwnLeave(&navigation, store: store)
        let ownID = try #require(subject)
        #expect(ownID == employeeID)
        let grants = EmployeeReadGrants(home: .granted, leave: .granted(employeeID: ownID.uuidString))
        model.setAccess(scope: scope, grants: grants)
        await model.loadHome()
        await model.setLeaveStatus(.approved)
        model.setSearch("Sample")
        let retiredID = try #require(model.visibleLeaveRows.first?.id)
        #expect(model.leaveRequest(id: retiredID) != nil)

        await api.deferNextLeave()
        let oldRead = Task { await model.refreshLeave() }
        await api.waitForDeferredLeave()
        retire(&navigation, store: store, model: model, retiredID: retiredID)
        await verifyNoEmployeeRead(model, api: api)

        // Same session and generation; only the presentation/read epoch changed.
        let reopenedSubject = enterOwnLeave(&navigation, store: store)
        #expect(reopenedSubject == ownID)
        let stillCurrent = await session.isCurrent(scope)
        #expect(stillCurrent)
        model.setAccess(scope: scope, grants: grants)
        await api.setLeaveRowID("sample-row-current")
        await model.loadLeave()
        #expect(model.visibleLeaveRows.map(\.id) == ["sample-row-current"])

        await api.completeDeferredLeave()
        await oldRead.value
        #expect(navigation.visibleDestination(in: store, at: now) == employeeLeave)
        #expect(model.visibleLeaveRows.map(\.id) == ["sample-row-current"])
        #expect(model.leaveRequest(id: retiredID) == nil)
    }

    @Test func sameSessionRouteRoundTripCannotPublishRetiredLeaveAndDoesNotReadOtherRoute() async throws {
        let (session, scope) = try await makeSession()
        let api = AcceptanceReadService()
        let model = EmployeeReadModel(api: api, authorization: session)
        let employeeID = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        let (store, admittedNavigation) = try makeHybridAuthority(scope, employeeID: employeeID)
        var navigation = admittedNavigation
        let ownID = try #require(enterOwnLeave(&navigation, store: store))
        let leaveGrants = EmployeeReadGrants(home: .denied, leave: .granted(employeeID: ownID.uuidString))
        model.setAccess(scope: scope, grants: leaveGrants)
        await model.loadLeave()
        let retiredID = try #require(model.visibleLeaveRows.first?.id)
        let retiredEpoch = navigation.navigationEpoch
        let retiredReadRevision = model.accessRevision
        await api.deferNextLeave()
        let oldRead = Task { await model.refreshLeave() }
        await api.waitForDeferredLeave()

        let openedHome = navigation.open(employeeHome, in: store, at: now)
        #expect(openedHome)
        // The shell retires the old model synchronously before admitting the selected route alone.
        model.setAccess(scope: nil)
        model.setAccess(scope: scope, grants: EmployeeReadGrants(home: .granted, leave: .denied))
        #expect(model.accessRevision != retiredReadRevision)
        #expect(navigation.navigationEpoch != retiredEpoch)
        #expect(model.visibleLeaveRows.isEmpty)
        let beforeDenied = await api.callCount()
        await model.loadLeave()
        let afterDenied = await api.callCount()
        #expect(beforeDenied == afterDenied)
        #expect(model.leave == .denied)
        await model.loadHome()

        let returnedLeave = navigation.open(employeeLeave, in: store, at: now)
        #expect(returnedLeave)
        #expect(navigation.navigationEpoch != retiredEpoch)
        model.setAccess(scope: nil)
        model.setAccess(scope: scope, grants: leaveGrants)
        #expect(model.home == .idle)
        await api.setLeaveRowID("sample-row-current")
        await model.loadLeave()
        await api.completeDeferredLeave()
        await oldRead.value
        #expect(model.visibleLeaveRows.map(\.id) == ["sample-row-current"])
        #expect(model.leaveRequest(id: retiredID) == nil)
        #expect(model.home == .idle)
    }

    @Test func verifiedUnlinkedWorkSpaceNeverRestoresFormerPersonalReadsEvenWithPulseAccess() async throws {
        let (session, scope) = try await makeSession()
        let api = AcceptanceReadService()
        let model = EmployeeReadModel(api: api, authorization: session)
        let employeeID = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        let (admittedStore, admittedNavigation) = try makeHybridAuthority(scope, employeeID: employeeID)
        var store = admittedStore
        var navigation = admittedNavigation
        let subject = enterOwnLeave(&navigation, store: store)
        let ownID = try #require(subject)
        model.setAccess(
            scope: scope,
            grants: EmployeeReadGrants(home: .granted, leave: .granted(employeeID: ownID.uuidString))
        )
        await model.loadHome()
        await model.loadLeave()
        let retiredID = try #require(model.visibleLeaveRows.first?.id)

        await api.deferNextLeave()
        let oldRead = Task { await model.refreshLeave() }
        await api.waitForDeferredLeave()
        admitLimitedWorkSpace(&navigation, store: &store, model: model)
        let stillCurrent = await session.isCurrent(scope)
        #expect(stillCurrent)
        await verifyNoEmployeeRead(model, api: api)

        await api.completeDeferredLeave()
        await oldRead.value
        #expect(navigation.visibleDestination(in: store, at: now) == employeeHome)
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
        #expect(model.visibleLeaveRows.isEmpty)
        #expect(model.leaveRequest(id: retiredID) == nil)
    }

    private func admitLimitedWorkSpace(
        _ navigation: inout HRSpaceNavigation, store: inout EntitlementStore, model: EmployeeReadModel
    ) {
        let pending = store.beginRefresh()
        // Link removal can arrive on the same session. Clear personal data before
        // applying the new authority; only account Home/Me may be admitted.
        model.setAccess(scope: nil)
        #expect(navigation.visibleDestination(in: store, at: now) == nil)
        guard let scope = store.scope, let ticket = pending else {
            Issue.record("Expected a fresh authority ticket")
            return
        }
        let accepted = store.accept(
            EntitlementSession(
                scope: scope, validUntil: now.addingTimeInterval(300),
                products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
                capabilities: [],
                hrSpaceGrants: [
                    HRSpaceGrant(space: .management, access: .granted, destinations: [managementHome]),
                    HRSpaceGrant(
                        space: .employee, access: .granted,
                        destinations: [employeeHome, employeeMe, employeeLeave],
                        employeeIdentity: .unlinked, organizationPulseAccess: .verifiedOrganization
                    ),
                ]
            ),
            for: ticket,
            at: now
        )
        #expect(accepted)
        let landed = navigation.admit(from: store, at: now)
        #expect(landed)
        #expect(navigation.visibleDestination(in: store, at: now) == managementHome)
        #expect(!navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: now))
        let selected = navigation.select(space: .employee, in: store, at: now)
        #expect(selected)
        #expect(navigation.availableDestinations(in: store, space: .employee, at: now) == [employeeHome, employeeMe])
        #expect(navigation.hasVerifiedEmployeeOrganizationPulse(in: store, at: now))
        let openedLeave = navigation.open(employeeLeave, in: store, at: now)
        #expect(!openedLeave)
        #expect(navigation.ownEmployeeID(for: employeeLeave, in: store, at: now) == nil)
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
    }

    private func enterOwnLeave(_ navigation: inout HRSpaceNavigation, store: EntitlementStore) -> UUID? {
        let selected = navigation.select(space: .employee, in: store, at: now)
        #expect(selected)
        let opened = navigation.open(employeeLeave, in: store, at: now)
        #expect(opened)
        return navigation.ownEmployeeID(for: employeeLeave, in: store, at: now)
    }

    private func retire(
        _ navigation: inout HRSpaceNavigation, store: EntitlementStore,
        model: EmployeeReadModel, retiredID: String
    ) {
        let oldEpoch = navigation.navigationEpoch
        let oldReadRevision = model.accessRevision
        let selected = navigation.select(space: .management, in: store, at: now)
        #expect(selected)
        #expect(navigation.navigationEpoch != oldEpoch)
        // Immediately retire the old data in the same transaction as the space change.
        model.setAccess(scope: nil)
        #expect(model.accessRevision != oldReadRevision)
        #expect(navigation.visibleDestination(in: store, at: now) == managementHome)
        #expect(navigation.ownEmployeeID(for: employeeLeave, in: store, at: now) == nil)
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
        #expect(model.visibleLeaveRows.isEmpty)
        #expect(model.searchText.isEmpty)
        #expect(model.leaveStatus == .all)
        #expect(!model.canFilterLeave)
        #expect(model.leaveRequest(id: retiredID) == nil)
    }

    private func verifyNoEmployeeRead(_ model: EmployeeReadModel, api: AcceptanceReadService) async {
        let callsBefore = await api.callCount()
        await model.loadHome()
        await model.loadLeave()
        let callsAfter = await api.callCount()
        #expect(callsAfter == callsBefore)
    }

    private func makeHybridAuthority(
        _ scope: SessionScope, employeeID: UUID
    ) throws -> (EntitlementStore, HRSpaceNavigation) {
        let authorityScope = EntitlementScope(
            userID: scope.userID, sessionID: scope.sessionID,
            organizationID: scope.organizationID, personID: scope.personID, generation: scope.generation
        )
        var store = EntitlementStore()
        store.setScope(authorityScope)
        let pending = store.beginRefresh()
        let ticket = try #require(pending)
        let admitted = store.accept(
            EntitlementSession(
                scope: authorityScope,
                validUntil: now.addingTimeInterval(300),
                products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
                capabilities: [],
                hrSpaceGrants: [
                    HRSpaceGrant(space: .management, access: .granted, destinations: [managementHome]),
                    HRSpaceGrant(
                        space: .employee, access: .granted, destinations: [employeeHome, employeeLeave],
                        employeeIdentity: .linked(employeeID: employeeID)
                    ),
                ]
            ),
            for: ticket,
            at: now
        )
        #expect(admitted)
        var navigation = HRSpaceNavigation(policy: HRSpaceRoutingPolicy(
            implementedRoutes: [managementHome, employeeHome, employeeLeave, employeeMe]
        ))
        let landed = navigation.admit(from: store, at: now)
        #expect(landed)
        return (store, navigation)
    }

    private func makeSession() async throws -> (AuthSession, SessionScope) {
        let session = AuthSession(
            store: AcceptanceMemoryStore(), transport: AcceptanceSessionTransport(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let attempt = try await session.beginAuthentication()
        let state = try await session.establish(
            SessionTokens(accessToken: "sample-access-a", refreshToken: "sample-refresh-a", expiresIn: 600),
            expectedUserID: "sample-employee", attempt: attempt
        )
        guard case let .authorized(scope) = state else { throw SessionError.invalidResponse }
        return (session, scope)
    }
}
