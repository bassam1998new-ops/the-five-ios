import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// All models stay inside one Management Space epoch. No persistent workforce cache.
@MainActor
@Observable
public final class ManagementReadModel {
    public private(set) var dashboard: ManagementReadState<ManagementDashboardIdentity> = .idle
    public private(set) var tasks: ManagementReadState<ManagementReadWindow<ManagementTask>> = .idle
    public private(set) var approvals: [
        ManagementApprovalKind: ManagementReadState<ManagementReadWindow<ManagementApproval>>
    ] =
        [:]
    public private(set) var people: ManagementReadState<ManagementReadWindow<ManagementPerson>> = .idle
    public private(set) var personDetail: ManagementReadState<ManagementPersonDetail> = .idle
    public private(set) var selectedPerson: ManagementPersonSubject?
    public private(set) var accessRevision = UUID()
    public private(set) var grants = ManagementReadGrants.unknown

    public private(set) var approvalKind: ManagementApprovalKind?
    public private(set) var approvalStatus = ManagementApprovalStatus.pending
    public private(set) var approvalSearch = ""
    public private(set) var peopleStatus = ManagementPeopleStatus.all
    public private(set) var peopleSearch = ""

    private let api: any ManagementReadAPIProviding
    private let authorization: any SessionAuthorizationProviding
    private var scope: SessionScope?
    private let pageSize: Int
    private var visiblePeopleLimit = 0

    private enum Lane: Hashable {
        case dashboard, tasks, approvals, people, person
    }

    private var requests: [Lane: UUID] = [:]

    public init(
        api: any ManagementReadAPIProviding, authorization: any SessionAuthorizationProviding, pageSize: Int = 20
    ) {
        self.api = api
        self.authorization = authorization
        self.pageSize = min(100, max(1, pageSize))
    }

    /// The composition owner calls this synchronously during scope and space retirement.
    public func setAccess(scope: SessionScope?, grants: ManagementReadGrants = .unknown) {
        let admitted = scope == nil ? .unknown : grants
        guard self.scope != scope || self.grants != admitted else { return }
        accessRevision = UUID()
        self.scope = scope
        self.grants = admitted
        requests.removeAll()
        dashboard = .idle
        tasks = .idle
        approvals = [:]
        people = .idle
        personDetail = .idle
        selectedPerson = nil
        approvalKind = nil
        approvalStatus = .pending
        approvalSearch = ""
        peopleStatus = .all
        peopleSearch = ""
        visiblePeopleLimit = 0
    }

    public func loadHome() async {
        // Tasks is a separate admitted destination, not another Home data source.
        await loadDashboard()
    }

    public func loadDashboard() async {
        let request = start(.dashboard)
        guard let scope else {
            dashboard = .idle
            return
        }
        switch grants.home {
        case .unknown:
            dashboard = .unavailable
            return
        case .denied:
            dashboard = .denied
            return
        case .granted: dashboard = .loading
        }
        guard await preflight(scope, request: request, lane: .dashboard) else {
            if active(scope, request: request, lane: .dashboard) {
                dashboard = .unavailable
            }
            return
        }
        let result = await api.dashboard(scope: scope)
        guard await finish(scope, request: request, lane: .dashboard) else { return }
        dashboard = dashboardState(result, scope: scope)
    }

    private func dashboardState(
        _ result: ManagementReadResult<ManagementDashboardIdentity>, scope: SessionScope
    ) -> ManagementReadState<ManagementDashboardIdentity> {
        switch result {
        case let .success(identity):
            guard identity.userID == scope.userID, identity.organizationID == scope.organizationID else {
                return .unavailable
            }
            return .content(identity)
        case .denied: return .denied
        case .authenticationRequired, .unavailable: return .unavailable
        }
    }

    public func loadTasks() async {
        let request = start(.tasks)
        guard let scope else {
            tasks = .idle
            return
        }
        switch grants.tasks {
        case .unknown:
            tasks = .unavailable
            return
        case .denied:
            tasks = .denied
            return
        case .granted: tasks = .loading
        }
        guard await preflight(scope, request: request, lane: .tasks) else {
            if active(scope, request: request, lane: .tasks) {
                tasks = .unavailable
            }
            return
        }
        let result = await api.myTasks(scope: scope)
        guard await finish(scope, request: request, lane: .tasks) else { return }
        tasks = windowState(result, id: \.id) { $0.ownerUserID == scope.userID }
    }

    private func start(_ lane: Lane) -> UUID {
        let request = UUID()
        requests[lane] = request
        return request
    }

    private func active(_ scope: SessionScope, request: UUID, lane: Lane) -> Bool {
        self.scope == scope && requests[lane] == request
    }

    private func preflight(_ scope: SessionScope, request: UUID, lane: Lane) async -> Bool {
        guard active(scope, request: request, lane: lane) else { return false }
        let current = await authorization.prepareRead(for: scope)
        guard active(scope, request: request, lane: lane) else { return false }
        if !current {
            setAccess(scope: nil)
        }
        return current
    }

    private func finish(_ scope: SessionScope, request: UUID, lane: Lane) async -> Bool {
        let current = await authorization.isCurrent(scope)
        guard active(scope, request: request, lane: lane) else { return false }
        if !current {
            setAccess(scope: nil)
            return false
        }
        return true
    }

    private func windowState<Row: Equatable & Sendable>(
        _ result: ManagementReadResult<ManagementReadWindow<Row>>, id: KeyPath<Row, some Hashable>,
        permits: (Row) -> Bool
    ) -> ManagementReadState<ManagementReadWindow<Row>> {
        switch result {
        case let .success(window):
            guard window.rows.allSatisfy(permits),
                  Set(window.rows.map { $0[keyPath: id] }).count == window.rows.count
            else { return .unavailable }
            if window.rows.isEmpty {
                return window.coverage == .complete ? .empty : .unavailable
            }
            return .content(window)
        case .denied: return .denied
        case .authenticationRequired, .unavailable: return .unavailable
        }
    }
}

public extension ManagementReadModel {
    /// Do not request 'all' kinds and discard unauthorized kinds after receiving them.
    /// Individual granted kinds have separate success/failure state and no inferred aggregate.
    var approvalKinds: [ManagementApprovalKind] {
        guard case let .granted(grant) = grants.approvals else { return [] }
        return ManagementApprovalKind.allCases.filter { grant.kinds.contains($0) }
    }

    var visibleApprovalKinds: [ManagementApprovalKind] {
        approvalKinds.filter { approvalKind == nil || $0 == approvalKind }
    }

    func loadApprovals() async {
        let request = start(.approvals)
        approvals = [:]
        guard let scope, case let .granted(grant) = grants.approvals else { return }
        let kinds = approvalKinds
        approvals = Dictionary(uniqueKeysWithValues: kinds.map { ($0, .loading) })
        for kind in kinds {
            guard await preflight(scope, request: request, lane: .approvals) else {
                if active(scope, request: request, lane: .approvals) {
                    approvals[kind] = .unavailable
                }
                continue
            }
            let result = await api.approvals(scope: scope, kind: kind)
            guard await finish(scope, request: request, lane: .approvals) else { return }
            approvals[kind] = windowState(result, id: \.id) {
                $0.id.kind == kind && grant.permits($0.id)
            }
        }
    }

    func setApprovalKind(_ kind: ManagementApprovalKind?) {
        guard kind == nil || approvalKinds.contains(where: { $0 == kind }) else { return }
        approvalKind = kind
    }

    func setApprovalStatus(_ status: ManagementApprovalStatus) {
        approvalStatus = status
    }

    func setApprovalSearch(_ search: String) {
        approvalSearch = search
    }

    func approvalRows(for kind: ManagementApprovalKind) -> [ManagementApproval] {
        guard case let .content(window)? = approvals[kind] else { return [] }
        let query = approvalSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return window.rows.filter { row in
            (approvalStatus == .all || row.isPending)
                && (query.isEmpty || [row.title, row.subtitle].contains { $0.localizedStandardContains(query) })
        }
        .sorted { lhs, rhs in
            lhs.createdAt == rhs.createdAt
                ? lhs.id.recordID.uuidString < rhs.id.recordID.uuidString : lhs.createdAt > rhs.createdAt
        }
    }

    func approvalRecord(_ key: ManagementApprovalKey) -> ManagementApproval? {
        guard case let .granted(grant) = grants.approvals, grant.permits(key),
              case let .content(window)? = approvals[key.kind]
        else { return nil }
        return window.rows.first { $0.id == key }
    }
}

public extension ManagementReadModel {
    func loadPeople() async {
        let request = start(.people)
        visiblePeopleLimit = 0
        clearPersonDetail()
        guard let scope else {
            people = .idle
            return
        }
        let permitted: Set<ManagementPersonSubject>
        switch grants.people {
        case .unknown:
            people = .unavailable
            return
        case .denied:
            people = .denied
            return
        case let .granted(subjects):
            people = .loading
            permitted = subjects
        }
        guard await preflight(scope, request: request, lane: .people) else {
            if active(scope, request: request, lane: .people) {
                people = .unavailable
            }
            return
        }
        let result = await api.people(scope: scope)
        guard await finish(scope, request: request, lane: .people) else { return }
        if case let .success(window) = result, !hasUniquePeopleSubjects(window.rows) {
            people = .unavailable
            return
        }
        people = windowState(result, id: \.id) { permitted.contains($0.id) }
        visiblePeopleLimit = pageSize
    }

    private func hasUniquePeopleSubjects(_ rows: [ManagementPerson]) -> Bool {
        Set(rows.map(\.id.employeeID)).count == rows.count
            && Set(rows.map(\.id.personID)).count == rows.count
    }

    func loadPerson(_ subject: ManagementPersonSubject) async {
        let request = start(.person)
        selectedPerson = subject
        guard let scope else {
            personDetail = .idle
            return
        }
        guard canOpenPerson(subject) else {
            personDetail = .denied
            return
        }
        personDetail = .loading
        guard await preflight(scope, request: request, lane: .person) else {
            if active(scope, request: request, lane: .person) {
                personDetail = .unavailable
            }
            return
        }
        let result = await api.person(scope: scope, subject: subject)
        guard await finish(scope, request: request, lane: .person) else { return }
        switch result {
        case let .success(detail):
            guard detail.person.id == subject, canOpenPerson(subject) else {
                personDetail = .unavailable
                return
            }
            personDetail = .content(detail)
        case .denied: personDetail = .denied
        case .authenticationRequired, .unavailable: personDetail = .unavailable
        }
    }

    func clearPersonDetail() {
        _ = start(.person)
        selectedPerson = nil
        personDetail = .idle
    }

    func canOpenPerson(_ subject: ManagementPersonSubject) -> Bool {
        guard scope != nil,
              case let .granted(detailSubjects) = grants.personDetails, detailSubjects.contains(subject),
              case let .content(window) = people
        else { return false }
        return window.rows.contains { $0.id == subject }
    }

    func setPeopleSearch(_ query: String) {
        peopleSearch = query
        visiblePeopleLimit = pageSize
    }

    func setPeopleStatus(_ status: ManagementPeopleStatus) {
        peopleStatus = status
        visiblePeopleLimit = pageSize
    }

    var visiblePeople: [ManagementPerson] {
        Array(filteredPeople.prefix(visiblePeopleLimit))
    }

    var canRevealMorePeople: Bool {
        visiblePeopleLimit < filteredPeople.count
    }

    func revealMorePeople() {
        visiblePeopleLimit = min(visiblePeopleLimit + pageSize, filteredPeople.count)
    }

    private var filteredPeople: [ManagementPerson] {
        guard case let .content(window) = people else { return [] }
        let term = peopleSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return window.rows.filter { person in
            let statusMatches = switch peopleStatus {
            case .all: true
            case .active: ["active", "on_leave"].contains(person.status)
            case .offboarded: person.status == "offboarded"
            }
            return statusMatches && (term.isEmpty
                || [person.name, person.jobTitle ?? "", person.department ?? "", person.branch ?? ""]
                .contains { $0.localizedStandardContains(term) })
        }
    }
}
