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
    private var newForm: RoleFormModel?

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
        _ = context.onRetirement { [weak self] in self?.retireRead() }
    }

    private func retireRead() {
        pages.retire(APIProblem(.denied))
        detail.retire(APIProblem(.denied))
        for write in actions.values { write.retire() }
        actions = [:]
        forms = [:]
        newForm = nil
        lastDone = nil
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
        guard let role else {
            if let newForm, newForm.creation.isLocked { return newForm }
            let form = RoleFormModel(owner: self, editing: nil)
            newForm = form
            return form
        }
        if let form = forms[role.id], form.update.isLocked {
            return form
        }
        reviewedWrite(role.id).edited()
        let form = RoleFormModel(owner: self, editing: role)
        forms[role.id] = form
        return form
    }

    func perform(_ action: RoleAction, on id: UUID) async {
        guard context.isCurrent(), let role = detail.value?.role, role.id == id,
              detail.problem == nil, !detail.isLoading, role.status != .archived else { return }
        let write = reviewedWrite(id)
        guard !write.isLocked else { return }
        lastDone = nil
        let result = await write.run(
            context, intent: .action(role, action), retryReview: { [weak self] in
                await self?.reviewRole(role) ?? .failure(APIProblem(.denied))
            }, send: { [weak self] key in
                await self?.send(action, id, key) ?? .failure(APIProblem(.denied))
            }, check: { [weak self] in
                await self?.check(id) { $0.status == action.status } ?? .failure(APIProblem(.unreachable))
            }
        )
        switch result {
        case .success:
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

    func reviewedWrite(_ id: UUID) -> RepeatableWrite {
        if let write = actions[id] { return write }
        let write = RepeatableWrite()
        actions[id] = write
        return write
    }

    private func send(_ action: RoleAction, _ id: UUID, _ key: UUID) async -> Result<UUID, APIProblem> {
        switch action {
        case .markFilled: await api.setHiringRoleStatus(scope, key: key, id: id, .placed).map(\.id)
        case .reopen: await api.setHiringRoleStatus(scope, key: key, id: id, .open).map(\.id)
        case .archive: await api.archiveHiringRole(scope, key: key, id: id)
        }
    }

    /// Before retrying an unconfirmed non-CAS mutation, only the exact reviewed role admits the resend.
    func reviewRole(_ original: HiringRole) async -> Result<Bool, APIProblem> {
        let result = await api.hiringRole(scope, id: original.id)
        guard context.isCurrent(), !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
        return result.map { $0.role == original }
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
        guard context.isCurrent() else { retireRead(); return }
        if problem.concernsSession {
            report(problem)
        }
        await forget(problem)
    }

    /// Drops everything when the problem means it may no longer be seen.
    func forget(_ problem: APIProblem) async {
        guard problem.removesAccess else { return }
        for write in actions.values { write.retire() }
        actions = [:]
        forms = [:]
        newForm = nil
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
