import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// The role list retains only the fields it needs, not contact, pay or CV data.
struct RoleReviewCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let title: String?
    let company: String?
}

struct RoleReviewList: HiringList {
    let rows: [RoleReviewCandidate]
    let total: Int
}

struct RoleReviewQuestion: HiringQuestion {
    var search: String
}

/// Read-only review of a specific role. Two distinct candidates may be selected; selection
/// keeps only their IDs and is independently re-verified before any comparison is shown.
@MainActor
@Observable
final class RoleCandidateReviewModel {
    let roleID: UUID
    let role = LiveLoad<HiringRoleDetail>()
    let pages = HiringPages<RoleReviewQuestion, RoleReviewList>(pageSize: 30)
    var query = ""
    private(set) var selected: [UUID] = []
    @ObservationIgnored let context: HRFeatureContext
    @ObservationIgnored private var reloadTicket = UUID()

    init(context: HRFeatureContext, roleID: UUID) {
        self.context = context
        self.roleID = roleID
        _ = context.onRetirement { [weak self] in self?.retireRead() }
    }

    private func retireRead() {
        reloadTicket = UUID()
        selected = []
        role.retire(APIProblem(.denied))
        pages.retire(APIProblem(.denied))
    }

    var question: RoleReviewQuestion {
        .init(search: query.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var declaredAccess: Bool {
        context.can(.management(.roles)) && context.can(.management(.candidates))
    }

    var hasCurrentRead: Bool {
        declaredAccess && role.value?.role.id == roleID
            && role.problem == nil && pages.load.problem == nil && pages.load.value != nil
            && !role.isLoading && !pages.load.isLoading
    }

    var canCompare: Bool {
        hasCurrentRead && selected.count == 2
    }

    func toggle(_ id: UUID) {
        guard hasCurrentRead, pages.load.value?.rows.contains(where: { $0.id == id }) == true else { return }
        if selected.contains(id) {
            selected.removeAll { $0 == id }
        } else if selected.count < 2 {
            selected.append(id)
        }
    }

    func clearSelection() {
        selected = []
    }

    func questionChanged() async {
        guard await pages.settle(question) else { return }
        await reload()
    }

    func reload() async {
        let ticket = UUID()
        reloadTicket = ticket
        guard declaredAccess else {
            await refuse(APIProblem(.denied))
            return
        }
        let roleProblem = await role.load(fresh: true) { [context, roleID] in
            await context.currentWorkAPI.hiringRole(context.scope, id: roleID)
        }
        guard reloadTicket == ticket, !Task.isCancelled else { return }
        if let roleProblem {
            await refuse(roleProblem)
            return
        }
        guard role.value?.role.id == roleID, role.value?.role.status != .archived else {
            await refuse(APIProblem(.notFound))
            return
        }
        let pageProblem = await pages.reload(question, read: read)
        guard reloadTicket == ticket, !Task.isCancelled else { return }
        if let pageProblem { await note(pageProblem) }
    }

    func loadMore() async {
        guard hasCurrentRead else { return }
        let ticket = reloadTicket
        let problem = await pages.loadMore(read: read)
        guard reloadTicket == ticket, !Task.isCancelled else { return }
        if let problem { await note(problem) }
    }

    private func read(
        _ question: RoleReviewQuestion, limit: Int, offset: Int
    ) async -> Result<RoleReviewList, APIProblem> {
        await context.currentWorkAPI.hiringCandidates(
            context.scope, roleID: roleID, search: question.search, limit: limit, offset: offset
        ).flatMap { page in
            guard page.candidates.allSatisfy({ !$0.isArchived }) else { return .failure(APIProblem(.unreachable)) }
            return .success(RoleReviewList(
                rows: page.candidates.map {
                    RoleReviewCandidate(id: $0.id, name: $0.name, title: $0.title, company: $0.company)
                },
                total: page.total
            ))
        }
    }

    private func note(_ problem: APIProblem) async {
        guard context.isCurrent() else { retireRead(); return }
        if problem.removesAccess || problem.kind == .notFound {
            await refuse(problem)
        } else if problem.concernsSession {
            context.report(problem)
        }
    }

    private func refuse(_ problem: APIProblem) async {
        reloadTicket = UUID()
        selected = []
        await role.refuse(problem)
        await pages.refuse(problem)
        if context.isCurrent(), problem.concernsSession { context.report(problem) }
    }
}
