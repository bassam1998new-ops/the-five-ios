import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct ManagementReadModelTests {
    @Test func fixtureReadsOnlyIndependentGrantedKindsAndPeopleDetails() async throws {
        let scope = makeScope()
        let fixture = makeFixture()
        let api = ManagementProbeAPI(fixture: fixture)
        let model = ManagementReadModel(api: api, authorization: ManagementFixtureAuth(scope), pageSize: 1)
        let grants = try #require(fixture.grants(for: scope))
        model.setAccess(scope: scope, grants: grants)
        await model.loadHome()
        #expect(model.tasks == .idle)
        #expect(grants.tasks == .denied)
        #expect(await api.callCount() == 1)
        #expect(await fixture.myTasks(scope: scope) == .denied)
        await model.loadApprovals()
        await model.loadPeople()
        #expect(model.approvalKinds == [.leave, .attendance])
        #expect(await api.approvalCalls() == [.leave, .attendance])
        #expect(model.approvalRows(for: .leave).count == 1)
        model.setApprovalStatus(.approved)
        let approved = try #require(model.approvalRows(for: .leave).first)
        #expect(model.approvalRows(for: .leave).count == 1)
        #expect(approved.title == "Sample medical leave B")
        #expect(approved.status == "approved")
        #expect(model.approvalRecord(approved.id) == approved)
        #expect(model.approvalRows(for: .attendance).isEmpty)
        model.setApprovalStatus(.all)
        #expect(model.approvalRows(for: .leave).count == 2)
        model.setApprovalSearch("medical")
        #expect(model.approvalRows(for: .leave).count == 1)
        model.setApprovalSearch("not received")
        #expect(model.approvalRows(for: .leave).isEmpty)
        #expect(model.visiblePeople.count == 1)
        let first = try #require(model.visiblePeople.first?.id)
        #expect(model.canOpenPerson(first))
        model.revealMorePeople()
        let second = try #require(model.visiblePeople.last?.id)
        #expect(!model.canOpenPerson(second))
        await model.loadPerson(second)
        #expect(model.personDetail == .denied)
        #expect(await api.detailCalls().isEmpty)
        await model.loadPerson(first)
        guard case let .content(detail) = model.personDetail else {
            Issue.record("Expected independently admitted record detail")
            return
        }
        #expect(detail.person.id == first)
        #expect(await api.detailCalls() == [first])
    }

    @Test func heldAndUnknownGrantsDoNotRequestAnyRecords() async {
        let scope = makeScope()
        let api = ManagementProbeAPI(fixture: makeFixture())
        let model = ManagementReadModel(api: api, authorization: ManagementFixtureAuth(scope))
        model.setAccess(scope: scope)
        await model.loadHome()
        await model.loadApprovals()
        await model.loadPeople()
        #expect(model.dashboard == .unavailable)
        #expect(model.tasks == .idle)
        await model.loadTasks()
        #expect(model.tasks == .unavailable)
        #expect(model.people == .unavailable)
        #expect(await api.callCount() == 0)
        model.setAccess(scope: scope, grants: ManagementReadGrants(
            home: .denied, approvals: .denied, people: .denied, personDetails: .denied, tasks: .denied
        ))
        await model.loadHome()
        await model.loadApprovals()
        await model.loadPeople()
        #expect(model.dashboard == .denied)
        #expect(model.tasks == .idle)
        await model.loadTasks()
        #expect(model.tasks == .denied)
        #expect(model.people == .denied)
        #expect(await api.callCount() == 0)
    }

    @Test func foreignAndDuplicateRowsRejectEntireWindowAndIncompleteEmptyNeverMeansZero() async throws {
        let scope = makeScope()
        let fixture = makeFixture()
        let api = ManagementProbeAPI(fixture: fixture)
        let model = ManagementReadModel(api: api, authorization: ManagementFixtureAuth(scope))
        let grants = try #require(fixture.grants(for: scope))
        model.setAccess(scope: scope, grants: grants)
        await api.setPeopleResult(.success(ManagementReadWindow(rows: [], coverage: .receivedOnly)))
        await model.loadPeople()
        #expect(model.people == .unavailable)
        await api.setPeopleResult(.success(ManagementReadWindow(rows: [], coverage: .complete)))
        await model.loadPeople()
        #expect(model.people == .empty)
        guard case let .success(window) = await fixture.people(scope: scope),
              let row = window.rows.first
        else {
            Issue.record("Expected synthetic source")
            return
        }
        await api.setPeopleResult(.success(ManagementReadWindow(rows: [row, row], coverage: .complete)))
        await model.loadPeople()
        #expect(model.people == .unavailable)
        let foreign = ManagementPerson(
            id: ManagementPersonSubject(employeeID: UUID(), personID: UUID()), name: "Foreign fixture",
            jobTitle: nil, department: nil, branch: nil, status: "active", startDate: nil
        )
        await api.setPeopleResult(.success(ManagementReadWindow(rows: [row, foreign], coverage: .receivedOnly)))
        await model.loadPeople()
        #expect(model.people == .unavailable)
        #expect(model.visiblePeople.isEmpty)
    }

    @Test func oneFailedOrIncompleteRequestKindDoesNotInvalidateAuthorizedOtherKind() async throws {
        let scope = makeScope()
        let fixture = makeFixture()
        let api = ManagementProbeAPI(fixture: fixture)
        let model = ManagementReadModel(api: api, authorization: ManagementFixtureAuth(scope))
        let grants = try #require(fixture.grants(for: scope))
        model.setAccess(scope: scope, grants: grants)
        await api.setApprovalResult(.success(ManagementReadWindow(rows: [], coverage: .receivedOnly)), for: .leave)
        await model.loadApprovals()
        #expect(model.approvals[.leave] == .unavailable)
        #expect(model.approvalRows(for: .attendance).count == 1)
        #expect(await api.approvalCalls() == [.leave, .attendance])
    }

    @Test func sameScopeRetirementSuppressesOldPendingRequestAndResetsControls() async throws {
        let scope = makeScope()
        let fixture = makeFixture()
        let api = ManagementProbeAPI(fixture: fixture)
        let model = ManagementReadModel(api: api, authorization: ManagementFixtureAuth(scope))
        let grants = try #require(fixture.grants(for: scope))
        model.setAccess(scope: scope, grants: grants)
        guard case let .granted(attendance) = grants.approvals else {
            Issue.record("Expected fixture approval grant")
            return
        }
        await model.loadApprovals()
        let old = try #require(model.approvalRows(for: .leave).first?.id)
        model.setApprovalStatus(.all)
        model.setApprovalSearch("Sample")
        model.setApprovalKind(.leave)
        await api.pauseNextApproval()
        let delayed = Task { await model.loadApprovals() }
        await api.waitForPausedApproval()
        model.setAccess(scope: nil)
        #expect(model.approvalRecord(old) == nil)
        #expect(model.approvalSearch.isEmpty)
        #expect(model.approvalStatus == .pending)
        #expect(model.approvalKind == nil)
        // Re-admit the same account, but with permission to read only the separate attendance kind.
        model.setAccess(scope: scope, grants: ManagementReadGrants(
            home: .granted,
            approvals: .granted(ManagementApprovalGrant(
                kinds: [.attendance], subjects: Set(attendance.subjects.filter { $0.kind == .attendance })
            ))
        ))
        await model.loadApprovals()
        await api.releaseApproval()
        await delayed.value
        #expect(model.approvalKinds == [.attendance])
        #expect(model.approvalRecord(old) == nil)
        #expect(model.approvals[.leave] == nil)
        #expect(model.approvalRows(for: .attendance).count == 1)
    }

    @Test func sameUserForeignWorkspaceCannotUseFixtureGrantsOrReadRecords() async {
        let scope = makeScope()
        let foreign = SessionScope(
            userID: scope.userID, sessionID: scope.sessionID, organizationID: "sample-org-b",
            personID: scope.personID, generation: UUID()
        )
        let fixture = makeFixture()
        #expect(fixture.grants(for: foreign) == nil)
        #expect(await fixture.dashboard(scope: foreign) == .denied)
        #expect(await fixture.people(scope: foreign) == .denied)
        #expect(await fixture.approvals(scope: foreign, kind: .leave) == .denied)
        #expect(await fixture.myTasks(scope: foreign) == .denied)
    }

    private func makeScope() -> SessionScope {
        SessionScope(
            userID: "sample-user-a", sessionID: "sample-session-a",
            organizationID: "sample-org-a", personID: "sample-person-a", generation: UUID()
        )
    }

    private func makeFixture() -> ManagementReviewFixture {
        let account = ManagementReviewAccount(
            context: SessionContext(
                userID: "sample-user-a", sessionID: "sample-session-a",
                organizationID: "sample-org-a", personID: "sample-person-a", isActive: true
            ),
            sample: .workforce
        )
        return ManagementReviewFixture(accounts: [account])
    }
}

private actor ManagementFixtureAuth: SessionAuthorizationProviding {
    let scope: SessionScope

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        value == scope
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError
            .signedOut
    }

    func rejectCredential(_ rejected: SessionCredential) async {}
}

private actor ManagementProbeAPI: ManagementReadAPIProviding {
    private let fixture: ManagementReviewFixture
    private var calls = 0
    private var kinds: [ManagementApprovalKind] = []
    private var subjects: [ManagementPersonSubject] = []
    private var approvalOverrides: [
        ManagementApprovalKind: ManagementReadResult<ManagementReadWindow<ManagementApproval>>
    ] =
        [:]
    private var peopleOverride: ManagementReadResult<ManagementReadWindow<ManagementPerson>>?
    private var pause = false
    private var pending: (
        CheckedContinuation<ManagementReadResult<ManagementReadWindow<ManagementApproval>>, Never>,
        ManagementReadResult<ManagementReadWindow<ManagementApproval>>
    )?
    private var waiter: CheckedContinuation<Void, Never>?

    init(fixture: ManagementReviewFixture) {
        self.fixture = fixture
    }

    func callCount() -> Int {
        calls
    }

    func approvalCalls() -> [ManagementApprovalKind] {
        kinds
    }

    func detailCalls() -> [ManagementPersonSubject] {
        subjects
    }

    func setPeopleResult(_ result: ManagementReadResult<ManagementReadWindow<ManagementPerson>>) {
        peopleOverride = result
    }

    func setApprovalResult(
        _ result: ManagementReadResult<ManagementReadWindow<ManagementApproval>>, for kind: ManagementApprovalKind
    ) {
        approvalOverrides[kind] = result
    }

    func pauseNextApproval() {
        pause = true
    }

    func waitForPausedApproval() async {
        if pending != nil {
            return
        }
        await withCheckedContinuation { waiter = $0 }
    }

    func releaseApproval() {
        guard let (continuation, result) = pending else { return }
        pending = nil
        continuation.resume(returning: result)
    }

    func dashboard(scope: SessionScope) async -> ManagementReadResult<ManagementDashboardIdentity> {
        calls += 1
        return await fixture.dashboard(scope: scope)
    }

    func approvals(
        scope: SessionScope, kind: ManagementApprovalKind
    ) async -> ManagementReadResult<ManagementReadWindow<ManagementApproval>> {
        calls += 1
        kinds.append(kind)
        let overrideResult = approvalOverrides[kind]
        let result = if let overrideResult {
            overrideResult
        } else {
            await fixture.approvals(scope: scope, kind: kind)
        }
        if pause {
            pause = false
            return await withCheckedContinuation { continuation in
                pending = (continuation, result)
                waiter?.resume()
                waiter = nil
            }
        }
        return result
    }

    func people(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementPerson>> {
        calls += 1
        if let peopleOverride {
            return peopleOverride
        }
        return await fixture.people(scope: scope)
    }

    func person(
        scope: SessionScope, subject: ManagementPersonSubject
    ) async -> ManagementReadResult<ManagementPersonDetail> {
        calls += 1
        subjects.append(subject)
        return await fixture.person(scope: scope, subject: subject)
    }

    func myTasks(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementTask>> {
        calls += 1
        return await fixture.myTasks(scope: scope)
    }
}
