import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct EmployeeReadModelTests {
    @Test func missingOrDeniedGrantNeverRequestsData() async {
        let scope = makeScope()
        let auth = FixtureAuthorization(scope)
        let api = FixtureEmployeeAPI(scope: scope, window: OwnLeaveWindow(requests: [], coverage: .complete))
        let model = EmployeeReadModel(api: api, authorization: auth)
        model.setAccess(scope: scope)
        await model.loadHome()
        await model.loadLeave()
        #expect(model.home == .unavailable)
        #expect(model.leave == .unavailable)
        model.setAccess(scope: scope, grants: EmployeeReadGrants(home: .denied, leave: .denied))
        await model.loadHome()
        await model.loadLeave()
        #expect(model.home == .denied)
        #expect(model.leave == .denied)
        #expect(await api.callCount() == 0)
    }

    @Test func incompleteEmptyIsUnavailableButCompleteEmptyIsEmpty() async {
        let scope = makeScope()
        let auth = FixtureAuthorization(scope)
        let api = FixtureEmployeeAPI(scope: scope, window: OwnLeaveWindow(requests: [], coverage: .limited))
        let model = EmployeeReadModel(api: api, authorization: auth)
        model.setAccess(scope: scope, grants: grants)
        await model.loadLeave()
        #expect(model.leave == .unavailable)
        await api.setWindow(OwnLeaveWindow(requests: [], coverage: .complete))
        await model.refreshLeave()
        #expect(model.leave == .empty)
    }

    @Test func onlyReceivedRowsPageAndSearchIncludingVerifiedZero() async {
        let scope = makeScope()
        let auth = FixtureAuthorization(scope)
        let rows = [row(id: "first", title: "Annual"), row(id: "second", title: "Medical")]
        let api = FixtureEmployeeAPI(scope: scope, window: OwnLeaveWindow(requests: rows, coverage: .limited))
        let model = EmployeeReadModel(api: api, authorization: auth, pageSize: 1)
        model.setAccess(scope: scope, grants: grants)
        await model.loadHome()
        guard case .content = model.home else {
            Issue.record("Expected own identity")
            return
        }
        await model.loadLeave()
        #expect(model.visibleLeaveRows == [rows[0]])
        #expect(model.visibleLeaveRows.first?.workdays == .verified(0))
        #expect(model.canRevealMoreLeaveRows)
        model.revealMoreLeaveRows()
        #expect(model.visibleLeaveRows == rows)
        #expect(!model.canRevealMoreLeaveRows)
        model.setSearch("medical")
        #expect(model.visibleLeaveRows == [rows[1]])
        model.setSearch("not-in-received-window")
        #expect(model.visibleLeaveRows.isEmpty)
        guard case .content = model.leave else {
            Issue.record("Local search must not claim complete empty history")
            return
        }
        await model.setLeaveStatus(.approved)
        #expect(await api.lastFilter() == .approved)
        #expect(await api.lastEmployee() == employeeID)
    }

    @Test func rejectsForeignSubjectAndClearsAllWhenScopeChanges() async {
        let scope = makeScope()
        let auth = FixtureAuthorization(scope)
        let wrong = row(id: "foreign", title: "Other", subject: "00000000-0000-4000-8000-000000000002")
        let api = FixtureEmployeeAPI(scope: scope, window: OwnLeaveWindow(requests: [wrong], coverage: .complete))
        let model = EmployeeReadModel(api: api, authorization: auth)
        model.setAccess(scope: scope, grants: grants)
        await model.loadLeave()
        #expect(model.leave == .unavailable)
        #expect(model.visibleLeaveRows.isEmpty)
        await model.loadHome()
        model.setAccess(scope: nil)
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
    }

    @Test func lateOldAccountResponseCannotPublishAfterAccountSwitch() async {
        let scope = makeScope()
        let next = makeScope(userID: "next-account")
        let auth = FixtureAuthorization(scope)
        let api = DeferredEmployeeAPI()
        let model = EmployeeReadModel(api: api, authorization: auth)
        model.setAccess(scope: scope, grants: grants)
        let task = Task { await model.loadHome() }
        await api.waitForRead()
        await auth.replace(next)
        model.setAccess(scope: next, grants: .unknown)
        await api.finish(
            .success(
                OwnHomeIdentity(
                    userID: scope.userID, organizationID: scope.organizationID, personID: scope.personID,
                    displayName: "Old fixture", roleLabel: nil, jobTitle: nil
                )
            )
        )
        await task.value
        #expect(model.home == .idle)
        #expect(model.leave == .idle)
    }

    private let employeeID = "00000000-0000-4000-8000-000000000001"

    private var grants: EmployeeReadGrants {
        EmployeeReadGrants(home: .granted, leave: .granted(employeeID: employeeID))
    }

    private func makeScope(userID: String = "fixture-user") -> SessionScope {
        SessionScope(
            userID: userID, sessionID: "fixture-session", organizationID: "fixture-org",
            personID: "fixture-person", generation: UUID()
        )
    }

    private func row(id: String, title: String, subject: String? = nil) -> OwnLeaveRequest {
        OwnLeaveRequest(
            id: id, employeeID: subject ?? employeeID, leaveTypeID: "fixture-type",
            leaveTypeName: title, startDate: "2027-01-01", endDate: "2027-01-02",
            status: "approved", workdays: .verified(0), reason: nil, decisionNote: nil
        )
    }
}

private actor FixtureAuthorization: SessionAuthorizationProviding {
    private var scope: SessionScope?

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func replace(_ scope: SessionScope?) {
        self.scope = scope
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        value == scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    /// This read-model test seam never issues credentials; it conservatively retires a matching scope.
    func rejectCredential(_ rejected: SessionCredential) async {
        if rejected.scope == scope {
            scope = nil
        }
    }
}

private actor FixtureEmployeeAPI: EmployeeReadAPIProviding {
    private let identity: OwnHomeIdentity
    private var window: OwnLeaveWindow
    private var calls = 0
    private var employee: String?
    private var filter: OwnLeaveStatusFilter?

    init(scope: SessionScope, window: OwnLeaveWindow) {
        identity = OwnHomeIdentity(
            userID: scope.userID, organizationID: scope.organizationID, personID: scope.personID,
            displayName: "Fixture", roleLabel: nil, jobTitle: nil
        )
        self.window = window
    }

    func setWindow(_ next: OwnLeaveWindow) {
        window = next
    }

    func callCount() -> Int {
        calls
    }

    func lastEmployee() -> String? {
        employee
    }

    func lastFilter() -> OwnLeaveStatusFilter? {
        filter
    }

    func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity> {
        calls += 1
        return .success(identity)
    }

    func ownLeave(
        scope: SessionScope, employeeID: String, status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        calls += 1
        employee = employeeID
        filter = status
        return .success(window)
    }
}

private actor DeferredEmployeeAPI: EmployeeReadAPIProviding {
    private var pending: CheckedContinuation<EmployeeReadResult<OwnHomeIdentity>, Never>?
    private var waiter: CheckedContinuation<Void, Never>?

    func ownHomeIdentity(scope: SessionScope) async -> EmployeeReadResult<OwnHomeIdentity> {
        await withCheckedContinuation { continuation in
            pending = continuation
            waiter?.resume()
            waiter = nil
        }
    }

    func waitForRead() async {
        if pending != nil {
            return
        }
        await withCheckedContinuation { waiter = $0 }
    }

    func finish(_ result: EmployeeReadResult<OwnHomeIdentity>) {
        pending?.resume(returning: result)
        pending = nil
    }

    func ownLeave(
        scope: SessionScope, employeeID: String, status: OwnLeaveStatusFilter
    ) async -> EmployeeReadResult<OwnLeaveWindow> {
        .unavailable
    }
}
