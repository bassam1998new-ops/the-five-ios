import CoreNetwork
import Foundation
import Observation

/// One colleague's balances and leave history, read a page at a time.
@MainActor
@Observable
final class EmployeeLeaveModel {
    let context: HRFeatureContext
    let person: UUID
    private(set) var balances = LiveLoad<LeaveBalances>()
    private(set) var history = LiveLoad<LeaveHistory>()
    let intents: ApprovalIntentStore
    @ObservationIgnored private lazy var undoWrite = makeWrite()
    var write: SafeWrite<LeaveUndo, UUID> { undoWrite }
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?
    @ObservationIgnored private let year = LeaveDay.today().year
    @ObservationIgnored private var ticket = UUID()
    private var consumed = 0

    init(context: HRFeatureContext, person: UUID) {
        self.context = context
        self.person = person
        intents = context.approvalIntentStore ?? ApprovalIntentStore(
            scope: context.scope, authorityRevision: context.authorityRevision, space: context.space
        )
        context.onRetirement { [weak self] in self?.retire() }
    }

    private var isCurrent: Bool {
        context.isCurrent() && (context.approvalIntentStore?.matches(
            scope: context.scope, authorityRevision: context.authorityRevision, space: context.space
        ) ?? true)
    }

    private func retire() {
        ticket = UUID()
        balances = LiveLoad()
        history = LiveLoad()
        write.retire()
        consumed = 0
        isLoadingMore = false
        moreProblem = nil
    }

    func canUndo(_ row: PastLeave) -> Bool {
        isCurrent && !history.isLoading && history.problem == nil && row.canUndo
            && history.value?.items.contains(row) == true && !intents.isOpen(.init(kind: .leave, id: row.id))
    }

    func hasOriginal(_ id: UUID) -> Bool {
        isCurrent && history.problem == nil && !history.isLoading
            && history.value?.items.contains(where: { $0.id == id }) == true
            && intents.uncertainIDs.contains(.init(kind: .leave, id: id))
            && originalUndo(id) != nil
    }

    private func originalUndo(_ id: UUID) -> LeaveUndo? {
        if case let .withdrawal(undo) = intents.intent(.init(kind: .leave, id: id)) { return undo }
        return nil
    }

    func recover(_ id: UUID) async {
        guard hasOriginal(id), let undo = originalUndo(id), undo.id == id, write.isOpen(to: id) else { return }
        await write.send(undo)
        if write.isSaved { await load() }
    }

    func undo(_ id: UUID, note: String) async {
        guard isCurrent, write.isOpen(to: id) else { return }
        if write.unconfirmedDraft?.id == id {
            await write.retry()
            if write.isSaved { await load() }
            return
        }
        guard let row = history.value?.items.first(where: { $0.id == id }), canUndo(row) else { return }
        await write.withdraw(id, note: note, report: { context.reportManagementProblem($0) }, reload: load)
    }

    private func makeWrite() -> SafeWrite<LeaveUndo, UUID> {
        SafeWrite { [weak self] undo, key in
            guard let self, isCurrent, history.problem == nil, !history.isLoading,
                  let row = history.value?.items.first(where: { $0.id == undo.id })
            else {
                return .failure(APIProblem(.denied))
            }
            let id = ApprovalItem.ID(kind: .leave, id: undo.id)
            let intent = ApprovalIntent.withdrawal(undo)
            return await intents.run(id, intent: intent, proposedKey: key, canStart: row.canUndo) { originalKey, _ in
                await self.context.managementAPI.undoLeaveApproval(self.context.scope, key: originalKey, undo)
            }
        }
    }

    func load() async {
        guard isCurrent else { return }
        let current = UUID()
        ticket = current
        consumed = 0
        moreProblem = nil
        isLoadingMore = false
        await context.reportManagementProblem(balances.load(fresh: true) {
            await context.managementAPI.teamLeaveBalances(context.scope, year: year).flatMap {
                $0.people.contains(where: { $0.id == self.person })
                    ? .success($0.balances(of: self.person)) : .failure(APIProblem(.notFound))
            }
        })
        guard isCurrent, ticket == current else { return }
        await context.reportManagementProblem(history.load(fresh: true) {
            await context.managementAPI.employeeLeaveHistory(context.scope, employee: person, offset: 0)
        })
        guard isCurrent, ticket == current else { return }
        consumed = history.value?.items.count ?? 0
    }

    func loadMore() async {
        guard isCurrent, !isLoadingMore, !history.isLoading, history.problem == nil,
              let shown = history.value, shown.hasMore else { return }
        isLoadingMore = true
        moreProblem = nil
        let current = ticket
        let offset = consumed
        let result = await context.managementAPI.employeeLeaveHistory(context.scope, employee: person, offset: offset)
        guard isCurrent, ticket == current, history.value == shown else { return }
        isLoadingMore = false
        switch result {
        case let .success(page):
            consumed = offset + page.items.count
            history.replace(shown.adding(page))
        case let .failure(problem):
            if [.denied, .signedOut, .updateRequired, .notFound].contains(problem.kind) {
                history.retire(problem)
            }
            moreProblem = problem
            context.reportManagementProblem(problem)
        }
    }
}
