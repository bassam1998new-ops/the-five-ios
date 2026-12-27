import CoreAuth
import CoreNetwork
import Foundation
import Observation

enum RoleAction: Equatable, Sendable {
    case markFilled, reopen, archive
}

@MainActor
@Observable
final class RolesModel {
    enum Filter: String, CaseIterable {
        case all, open, placed, archived
    }

    struct Question: HiringQuestion {
        var status: HiringRole.Status?
        var search: String
    }

    let pages: HiringPages<Question, HiringRoleList>
    let detail = LiveLoad<HiringRoleDetail>()
    var query = ""
    var filter = Filter.all
    private(set) var actions: [UUID: RepeatableWrite] = [:]
    private(set) var lastDone: (id: UUID, action: RoleAction)?
    /// An edit that could not be checked stays, so its sheet reopens where it was.
    private var forms: [UUID: RoleFormModel] = [:]

    @ObservationIgnored let context: HRFeatureContext
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext, pageSize: Int = 50) {
        pages = HiringPages(pageSize: pageSize)
        self.context = context
        api = context.currentWorkAPI
        scope = context.scope
        report = context.report
    }

    var list: LiveLoad<HiringRoleList> {
        pages.load
    }

    var rows: [HiringRole] {
        list.value?.roles ?? []
    }

    var isFiltered: Bool {
        question.status != nil || !question.search.isEmpty
    }

    /// The status and title search the server is asked for.
    var question: Question {
        Question(
            status: HiringRole.Status(rawValue: filter.rawValue),
            search: query.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func questionChanged(debounce: Duration = .milliseconds(350)) async {
        guard await pages.settle(question, debounce: debounce) else { return }
        await reload()
    }

    func reload() async {
        if let problem = await pages.reload(question, read: read) {
            await tell(problem)
        }
    }

    func loadMore() async {
        if let problem = await pages.loadMore(read: read) {
            await tell(problem)
        }
    }

    private func read(_ question: Question, limit: Int, offset: Int) async -> Result<HiringRoleList, APIProblem> {
        await api.hiringRoles(
            scope, status: question.status, search: question.search, limit: limit, offset: offset
        )
    }

    func open(_ id: UUID, fresh: Bool = true) async {
        let fresh = fresh || detail.value?.role.id != id
        if let problem = await detail.load(fresh: fresh, { [api, scope] in await api.hiringRole(scope, id: id) }) {
            await tell(problem)
        }
    }

    func form(editing role: HiringRole?) -> RoleFormModel {
        guard let role else { return RoleFormModel(owner: self, editing: nil) }
        if let form = forms[role.id], form.isLocked {
            return form
        }
        let form = RoleFormModel(owner: self, editing: role)
        forms[role.id] = form
        return form
    }

    func perform(_ action: RoleAction, on id: UUID) async {
        let write = actions[id] ?? RepeatableWrite()
        guard !write.isLocked else { return }
        actions[id] = write
        lastDone = nil
        let result = await write.run {
            await send(action, id)
        } check: { [weak self] in
            await self?.check(id) { $0.status == action.status } ?? .failure(APIProblem(.unreachable))
        }
        switch result {
        case .success:
            actions[id] = nil
            lastDone = (id, action)
            await refresh(id)
        case let .failure(problem):
            await tell(problem)
            if [.notFound, .conflict].contains(problem.kind) {
                await refresh(id)
            }
        case nil:
            break
        }
    }

    private func send(_ action: RoleAction, _ id: UUID) async -> Result<UUID, APIProblem> {
        switch action {
        case .markFilled: await api.setHiringRoleStatus(scope, id: id, .placed).map(\.id)
        case .reopen: await api.setHiringRoleStatus(scope, id: id, .open).map(\.id)
        case .archive: await api.archiveHiringRole(scope, id: id)
        }
    }

    /// Reads the role again and shows what it says now.
    func check(_ id: UUID, _ isThere: (HiringRole) -> Bool) async -> Result<Bool, APIProblem> {
        switch await api.hiringRole(scope, id: id) {
        case let .success(value):
            if detail.value?.role.id == id {
                detail.replace(value)
            }
            await reload()
            return .success(isThere(value.role))
        case let .failure(problem):
            await tell(problem)
            return .failure(problem)
        }
    }

    func refresh(_ id: UUID) async {
        if detail.value?.role.id == id {
            await open(id, fresh: false)
        }
        await reload()
    }

    func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        await forget(problem)
    }

    /// Drops everything when the problem means it may no longer be seen.
    func forget(_ problem: APIProblem) async {
        guard problem.removesAccess else { return }
        actions = [:]
        forms = [:]
        lastDone = nil
        await pages.refuse(problem)
        await detail.refuse(problem)
    }
}

extension RoleAction {
    /// The status the role has once the action is saved.
    var status: HiringRole.Status {
        switch self {
        case .markFilled: .placed
        case .reopen: .open
        case .archive: .archived
        }
    }
}
