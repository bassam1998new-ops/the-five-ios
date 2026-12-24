import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

/// Exercise the real session, route and read owners together with in-process, synthetic services.
/// The test explicitly performs the coordinator's transitions. Native UI wiring is a separate gate.
@MainActor
struct EmployeeJourneyAcceptanceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let homeRoute = AppRoute.destination(.hr, .home)
    private let leaveRoute = AppRoute.destination(.hr, .ownLeave)
    private let homeGrant = "fixture.home"
    private let leaveGrant = "fixture.own-leave"
    private let firstEmployee = "00000000-0000-4000-8000-000000000001"

    @Test func permissionRefreshRemovesVisibleRouteAndPreviouslyReadEmployeeData() async throws {
        let authorization = AuthSession(
            store: AcceptanceMemoryStore(),
            transport: AcceptanceSessionTransport(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let api = AcceptanceReadService()
        let model = EmployeeReadModel(api: api, authorization: authorization)
        var router = makeRouter()
        let scope = try await establish(authorization, account: "a")
        let routerScope = entitlementScope(scope)
        try admitReadRoutes(routerScope, router: &router)
        let opened = router.open(leaveRoute, at: now)
        #expect(opened)
        await readOwnEmployee(model, scope: scope)
        #expect(router.visibleRoute(at: now) == leaveRoute)
        #expect(model.home == .content(AcceptanceReadService.identity(scope)))
        #expect(model.visibleLeaveRows.count == 1)
        let oldID = try #require(model.visibleLeaveRows.first?.id)
        #expect(model.leaveRequest(id: oldID) != nil)

        // The coordinator must retire presentation and data before waiting for fresh authority.
        let refresh = router.beginRefresh()
        let refreshTicket = try #require(refresh)
        model.setAccess(scope: scope)
        #expect(router.visibleRoute(at: now) == nil)
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
        #expect(model.visibleLeaveRows.isEmpty)
        #expect(model.leaveRequest(id: oldID) == nil)

        let homeOnly = router.accept(
            snapshot(routerScope, grants: [homeGrant]),
            for: refreshTicket,
            at: now
        )
        #expect(homeOnly)
        model.setAccess(scope: scope, grants: EmployeeReadGrants(home: .granted, leave: .denied))
        let callsBefore = await api.callCount()
        let refused = router.open(leaveRoute, at: now)
        #expect(!refused)
        #expect(router.visibleRoute(at: now) == homeRoute)
        await model.loadLeave()
        #expect(model.leave == .denied)
        #expect(model.visibleLeaveRows.isEmpty)
        #expect(model.leaveRequest(id: oldID) == nil)
        let callsAfter = await api.callCount()
        #expect(callsAfter == callsBefore)
    }

    @Test func signOutAndSameUserDifferentOrganizationCannotReuseFirstJourneyData() async throws {
        let store = AcceptanceMemoryStore()
        let authorization = AuthSession(
            store: store,
            transport: AcceptanceSessionTransport(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let api = AcceptanceReadService()
        let model = EmployeeReadModel(api: api, authorization: authorization)
        var router = makeRouter()

        let first = try await establish(authorization, account: "a")
        let oldScope = entitlementScope(first)
        try admitReadRoutes(oldScope, router: &router)
        await readOwnEmployee(model, scope: first)
        let oldID = try #require(model.visibleLeaveRows.first?.id)
        #expect(model.leaveRequest(id: oldID) != nil)
        let oldRefresh = router.beginRefresh()
        let staleTicket = try #require(oldRefresh)

        let signOut = await authorization.signOut()
        #expect(signOut == .signedOut)
        let firstStillCurrent = await authorization.isCurrent(first)
        #expect(!firstStillCurrent)
        let saved = try store.read()
        #expect(saved == nil)
        let callsBeforeSignOut = await api.callCount()
        // Even before the coordinator observes the sign-out, a stale read cannot get another record.
        await model.loadLeave()
        let callsAfterSignOut = await api.callCount()
        #expect(callsAfterSignOut == callsBeforeSignOut)
        #expect(model.visibleLeaveRows.isEmpty)

        router.setScope(nil)
        model.setAccess(scope: nil)
        #expect(router.visibleRoute(at: now) == nil)
        #expect(model.home == .idle)
        #expect(model.leaveRequest(id: oldID) == nil)

        let next = try await establish(authorization, account: "b")
        #expect(next.userID == first.userID)
        #expect(next.organizationID != first.organizationID)
        #expect(next.generation != first.generation)
        router.setScope(entitlementScope(next))
        model.setAccess(scope: next)
        let late = router.accept(snapshot(oldScope, grants: [homeGrant, leaveGrant]), for: staleTicket, at: now)
        #expect(!late)
        #expect(router.visibleRoute(at: now) == nil)
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
        #expect(model.leaveRequest(id: oldID) == nil)
        await model.loadLeave()
        #expect(model.leave == .unavailable)
        let callsWithUnknownAccess = await api.callCount()
        #expect(callsWithUnknownAccess == callsBeforeSignOut)
    }

    @Test func expiredCredentialPreflightRecoversActualEmployeeHomeAndLeaveTogether() async throws {
        let clock = AcceptanceClock()
        let transport = AcceptanceSessionTransport()
        let session = AuthSession(store: AcceptanceMemoryStore(), transport: transport, now: { clock.read() })
        let api = AcceptanceReadService()
        let model = EmployeeReadModel(api: api, authorization: session)
        let scope = try await establish(session, account: "a")
        model.setAccess(
            scope: scope, grants: EmployeeReadGrants(home: .granted, leave: .granted(employeeID: firstEmployee))
        )
        clock.expire()
        let home = Task { await model.loadHome() }
        let leave = Task { await model.loadLeave() }
        await home.value
        await leave.value
        let renewals = await transport.refreshCalls
        #expect(renewals == 1)
        #expect(model.home == .content(AcceptanceReadService.identity(scope)))
        #expect(model.visibleLeaveRows.count == 1)
    }

    private func admitReadRoutes(_ scope: EntitlementScope, router: inout AppRouter) throws {
        router.setScope(scope)
        let pending = router.beginRefresh()
        let ticket = try #require(pending)
        let accepted = router.accept(snapshot(scope, grants: [homeGrant, leaveGrant]), for: ticket, at: now)
        #expect(accepted)
    }

    private func readOwnEmployee(_ model: EmployeeReadModel, scope: SessionScope) async {
        model.setAccess(
            scope: scope,
            grants: EmployeeReadGrants(home: .granted, leave: .granted(employeeID: firstEmployee))
        )
        await model.loadHome()
        await model.loadLeave()
    }

    private func establish(_ authorization: AuthSession, account: String) async throws -> SessionScope {
        let attempt = try await authorization.beginAuthentication()
        let state = try await authorization.establish(
            SessionTokens(
                accessToken: "sample-access-\(account)", refreshToken: "sample-refresh-\(account)", expiresIn: 600
            ),
            expectedUserID: "sample-employee", attempt: attempt
        )
        guard case let .authorized(scope) = state else {
            throw SessionError.invalidResponse
        }
        return scope
    }

    private func makeRouter() -> AppRouter {
        AppRouter(policy: AppRoutingPolicy(
            releasedProducts: [.hr],
            routes: [
                RouteCapability(route: homeRoute, capability: homeGrant),
                RouteCapability(route: leaveRoute, capability: leaveGrant),
            ]
        ))
    }

    private func entitlementScope(_ value: SessionScope) -> EntitlementScope {
        EntitlementScope(
            userID: value.userID, sessionID: value.sessionID,
            organizationID: value.organizationID, personID: value.personID, generation: value.generation
        )
    }

    private func snapshot(_ scope: EntitlementScope, grants: Set<String>) -> EntitlementSession {
        EntitlementSession(
            scope: scope, validUntil: now.addingTimeInterval(300),
            products: [EntitlementProductGrant(product: .hr, visibility: .enabled)],
            capabilities: grants
        )
    }
}

final class AcceptanceMemoryStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        lock.withLock { value = refreshToken }
    }

    func clear() throws {
        lock.withLock { value = nil }
    }
}

actor AcceptanceSessionTransport: SessionTransport {
    private(set) var refreshCalls = 0
    func refresh(refreshToken: String) async throws -> SessionTokens {
        guard refreshToken == "sample-refresh-a" else { throw SessionTransportFailure.invalidRefresh }
        refreshCalls += 1
        return SessionTokens(accessToken: "sample-access-a", refreshToken: "sample-refresh-rotated-a", expiresIn: 600)
    }

    func session(accessToken: String) async throws -> SessionContext {
        guard accessToken == "sample-access-a" || accessToken == "sample-access-b" else {
            throw SessionTransportFailure.unauthenticated
        }
        let suffix = accessToken == "sample-access-a" ? "a" : "b"
        return SessionContext(
            userID: "sample-employee", sessionID: "sample-session-\(suffix)",
            organizationID: "sample-organization-\(suffix)", personID: "sample-person-\(suffix)", isActive: true
        )
    }

    func signOut(accessToken: String) async throws {}
}

actor AcceptanceReadService: EmployeeReadAPIProviding {
    private var calls = 0
    private var nextLeaveIsDeferred = false
    private var pendingLeave: (CheckedContinuation<EmployeeReadResult<OwnLeaveWindow>, Never>, OwnLeaveWindow)?
    private var leaveWaiter: CheckedContinuation<Void, Never>?
    private var rowID: String?

    func deferNextLeave() {
        nextLeaveIsDeferred = true
    }

    func waitForDeferredLeave() async {
        if pendingLeave != nil {
            return
        }
        await withCheckedContinuation { leaveWaiter = $0 }
    }

    func completeDeferredLeave() {
        guard let (continuation, window) = pendingLeave else { return }
        pendingLeave = nil
        continuation.resume(returning: .success(window))
    }

    func setLeaveRowID(_ id: String) {
        rowID = id
    }

    func callCount() -> Int {
        calls
    }

    static func identity(_ scope: SessionScope) -> OwnHomeIdentity {
        OwnHomeIdentity(
            userID: scope.userID, organizationID: scope.organizationID, personID: scope.personID,
            displayName: "Sample person", roleLabel: nil, jobTitle: nil
        )
    }

    func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity> {
        calls += 1
        return .success(Self.identity(scope))
    }

    func ownLeave(
        scope: SessionScope, employeeID: String, status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        calls += 1
        let window = OwnLeaveWindow(requests: [
            OwnLeaveRequest(
                id: rowID ?? "sample-row-\(scope.organizationID)", employeeID: employeeID,
                leaveTypeID: "sample-type", leaveTypeName: "Sample leave",
                startDate: "2027-01-01", endDate: "2027-01-02",
                status: "approved", workdays: .verified(1), reason: nil, decisionNote: nil
            ),
        ], coverage: .complete)
        if nextLeaveIsDeferred {
            nextLeaveIsDeferred = false
            return await withCheckedContinuation { continuation in
                pendingLeave = (continuation, window)
                leaveWaiter?.resume()
                leaveWaiter = nil
            }
        }
        return .success(window)
    }
}

private final class AcceptanceClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    func read() -> Date {
        lock.withLock { now }
    }

    func expire() {
        lock.withLock { now = now.addingTimeInterval(601) }
    }
}
