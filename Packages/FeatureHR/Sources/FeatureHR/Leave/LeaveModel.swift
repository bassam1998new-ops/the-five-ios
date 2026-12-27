import CoreNetwork
import Foundation
import Observation

/// The person's own leave: balances for one year, their requests, and withdrawing an open one.
@MainActor
@Observable
public final class LeaveModel {
    public let context: HRFeatureContext
    public private(set) var balances = LiveLoad<LeaveBalances>()
    public private(set) var types = LiveLoad<[LeaveType]>()
    public private(set) var requests = LiveLoad<[LeaveRequest]>()
    /// What the server holds under the chosen status. `requests` stays whole for the pages that need it.
    public private(set) var matching = LiveLoad<[LeaveRequest]>()
    public let form: LeaveFormModel
    public let thisYear: Int
    public private(set) var year: Int
    /// Nil shows every request.
    public var filter: LeaveStatus?
    /// A withdrawal the server refused because the request had already changed.
    public private(set) var changedElsewhere: UUID?
    @ObservationIgnored var replyQuestions: [UUID: LeaveMessage] = [:]
    @ObservationIgnored var replies: [UUID: SafeWrite<String, UUID>] = [:]
    @ObservationIgnored private var cancels: [UUID: SafeWrite<UUID, UUID>] = [:]
    /// Confirmed withdrawals, so the page stays right when the next read fails.
    private var withdrawn: Set<UUID> = []
    private var matched: LeaveStatus?

    public init(context: HRFeatureContext, today: LeaveDay = .today()) {
        self.context = context
        thisYear = today.year
        year = today.year
        form = LeaveFormModel(context: context, today: today)
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    var isAdmitted: Bool { context.admitsOwn(.leave, requiring: [.leave]) }

    var api: LiveAPI { context.ownAPI(.leave, requiring: [.leave]) }

    private func retire() {
        balances = LiveLoad()
        types = LiveLoad()
        requests = LiveLoad()
        matching = LiveLoad()
        cancels.values.forEach { $0.retire() }
        replies.values.forEach { $0.retire() }
        cancels.removeAll()
        replies.removeAll()
        replyQuestions.removeAll()
        withdrawn.removeAll()
        changedElsewhere = nil
        form.retireOwnDraft()
    }

    public var yearChoices: [Int] {
        [thisYear - 1, thisYear, thisYear + 1]
    }

    public var allRequests: [LeaveRequest] {
        current(requests.value)
    }

    /// The read the list on screen comes from.
    public var listed: LiveLoad<[LeaveRequest]> {
        filter == nil ? requests : matching
    }

    public var shownRequests: [LeaveRequest] {
        current(listed.value).filter { filter == nil || $0.status == filter }
    }

    public func request(_ id: UUID) -> LeaveRequest? {
        allRequests.first { $0.id == id } ?? current(matching.value).first { $0.id == id }
    }

    private func current(_ rows: [LeaveRequest]?) -> [LeaveRequest] {
        guard isAdmitted else { return [] }
        return (rows ?? []).map { request in
            guard withdrawn.contains(request.id) else { return request }
            var copy = request
            copy.status = .cancelled
            return copy
        }
    }

    public func load() async {
        async let types: Void = loadTypes()
        async let balances: Void = loadBalances()
        async let requests: Void = loadRequests()
        _ = await (types, balances, requests)
    }

    public func loadTypes() async {
        guard isAdmitted else { return }
        let load = types
        let problem = await load.load { await api.leaveTypes(context.scope) }
        if isAdmitted, load === types { context.noteEmployeeProblem(problem) }
    }

    public func loadBalances(fresh: Bool = false) async {
        guard isAdmitted else { return }
        let year = year
        let load = balances
        let api = context.ownAPI(.leave, requiring: [.leave]) { [weak self] in self?.year == year }
        let problem = await load.load(fresh: fresh) { await api.leaveBalances(context.scope, year: year) }
        if isAdmitted, load === balances, self.year == year { context.noteEmployeeProblem(problem) }
    }

    public func loadRequests() async {
        guard isAdmitted else { return }
        let load = requests
        let problem = await load.load { await readOwnRequests() }
        guard isAdmitted, load === requests else { return }
        context.noteEmployeeProblem(problem)
        await loadMatching()
    }

    /// Asks the server for the chosen status. Nothing is asked while every status is shown.
    public func loadMatching() async {
        guard isAdmitted, let status = filter else { return }
        let fresh = matched != status
        matched = status
        let load = matching
        let problem = await load.load(fresh: fresh) { await readOwnRequests(status: status) }
        if isAdmitted, load === matching, filter == status { context.noteEmployeeProblem(problem) }
    }

    func readOwnRequests(status: LeaveStatus? = nil) async -> Result<[LeaveRequest], APIProblem> {
        let result = await api.leaveRequests(context.scope, of: .me, status: status)
        guard case let .success(rows) = result else { return result }
        guard rows.allSatisfy({ ($0.employeeID == nil || $0.employeeID == context.employeeID) && !$0.canDecide }),
              Set(rows.map(\.id)).count == rows.count else { return .failure(APIProblem(.unreachable)) }
        return result
    }

    public func selectYear(_ next: Int) async {
        guard next != year, yearChoices.contains(next) else { return }
        year = next
        await loadBalances(fresh: true)
    }

    // MARK: Withdraw

    public func cancelWrite(for id: UUID) -> SafeWrite<UUID, UUID> {
        if let write = cancels[id] {
            return write
        }
        let context = context
        let api = api
        let write = SafeWrite<UUID, UUID> { [weak self] draft, key in
            guard draft == id, self?.request(id) != nil else { return .failure(APIProblem(.outcomeUnknown)) }
            return await api.cancelLeaveRequest(context.scope, key: key, id: id)
        }
        cancels[id] = write
        return write
    }

    public func withdraw(_ id: UUID) async {
        guard isAdmitted, requests.problem == nil, !requests.isLoading,
              request(id)?.status.isOpen == true else { return }
        changedElsewhere = nil
        let write = cancelWrite(for: id)
        await write.send(id)
        guard isAdmitted else { return }
        if write.isSaved {
            await withdrawConfirmed(id)
        } else {
            await withdrawRefused(id)
        }
    }

    public func withdrawConfirmed(_ id: UUID) async {
        guard isAdmitted, cancelWrite(for: id).isSaved else { return }
        withdrawn.insert(id)
        await refresh()
    }

    public func withdrawRefused(_ id: UUID) async {
        guard isAdmitted, case let .refused(problem) = cancelWrite(for: id).phase else { return }
        context.noteEmployeeProblem(problem)
        if [.conflict, .notFound].contains(problem.kind) {
            changedElsewhere = id
            await refresh()
        }
    }

    /// After anything was saved.
    public func refresh() async {
        async let balances: Void = loadBalances()
        async let requests: Void = loadRequests()
        _ = await (balances, requests)
    }
}

extension HRFeatureContext {
    /// The answers that change what the whole app may show.
    func noteEmployeeProblem(_ problem: APIProblem?) {
        guard isCurrent(), let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        report(problem)
    }
}
