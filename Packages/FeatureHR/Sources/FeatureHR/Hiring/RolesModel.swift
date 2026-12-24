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

    typealias ActionWrite = SafeWrite<RoleAction, UUID>

    let list = LiveLoad<HiringRoleList>()
    let detail = LiveLoad<HiringRoleDetail>()
    var query = ""
    var filter = Filter.all
    private(set) var actions: [UUID: ActionWrite] = [:]
    private(set) var lastDone: (id: UUID, action: RoleAction)?
    /// Kept while a save is not confirmed, so closing the sheet cannot send it twice.
    private var forms: [UUID?: RoleFormModel] = [:]

    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext) {
        api = context.api
        scope = context.scope
        report = context.report
    }

    var rows: [HiringRole] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (list.value?.roles ?? []).filter { role in
            (filter == .all || role.status.rawValue == filter.rawValue)
                && (text.isEmpty || [role.title, role.department, role.city]
                    .contains { $0?.localizedStandardContains(text) == true })
        }
    }

    func reload() async {
        if let problem = await list.load({ [api, scope] in await api.hiringRoles(scope) }) {
            await tell(problem)
        }
    }

    func open(_ id: UUID, fresh: Bool = true) async {
        let fresh = fresh || detail.value?.role.id != id
        if let problem = await detail.load(fresh: fresh, { [api, scope] in await api.hiringRole(scope, id: id) }) {
            await tell(problem)
        }
    }

    func form(editing role: HiringRole?) -> RoleFormModel {
        if let form = forms[role?.id], form.isLocked {
            return form
        }
        let form = RoleFormModel(api: api, scope: scope, editing: role) { [weak self] result in
            await self?.saved(result)
        }
        forms[role?.id] = form
        return form
    }

    func perform(_ action: RoleAction, on id: UUID) async {
        let write = actions[id] ?? makeWrite(id)
        guard !write.isSending, write.unconfirmedDraft == nil else { return }
        actions[id] = write
        lastDone = nil
        await write.send(action)
    }

    private func makeWrite(_ id: UUID) -> ActionWrite {
        ActionWrite { [weak self, api, scope] action, key in
            let result: Result<UUID, APIProblem> = switch action {
            case .markFilled: await api.setHiringRoleStatus(scope, key: key, id: id, .placed).map(\.id)
            case .reopen: await api.setHiringRoleStatus(scope, key: key, id: id, .open).map(\.id)
            case .archive: await api.archiveHiringRole(scope, key: key, id: id)
            }
            await self?.settle(id, action, result)
            return result
        }
    }

    private func settle(_ id: UUID, _ action: RoleAction, _ result: Result<UUID, APIProblem>) async {
        guard actions[id] != nil else { return }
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
        }
    }

    private func saved(_ result: Result<HiringRole, APIProblem>) async {
        switch result {
        case let .success(role):
            await refresh(role.id)
        case let .failure(problem):
            await tell(problem)
        }
    }

    private func refresh(_ id: UUID) async {
        if detail.value?.role.id == id {
            await open(id, fresh: false)
        }
        await reload()
    }

    private func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        guard problem.removesAccess else { return }
        actions.values.forEach { $0.retire() }
        actions = [:]
        forms = [:]
        lastDone = nil
        await list.refuse(problem)
        await detail.refuse(problem)
    }
}
