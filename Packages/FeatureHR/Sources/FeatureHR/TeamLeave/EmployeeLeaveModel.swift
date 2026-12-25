import CoreNetwork
import Foundation
import Observation

/// One colleague's balances and leave history, read a page at a time.
@MainActor
@Observable
final class EmployeeLeaveModel {
    let context: HRFeatureContext
    let person: UUID
    let balances = LiveLoad<LeaveBalances>()
    let history = LiveLoad<LeaveHistory>()
    let write: SafeWrite<LeaveUndo, UUID>
    private(set) var isLoadingMore = false
    /// Why the next page did not arrive.
    private(set) var moreProblem: APIProblem?
    @ObservationIgnored private let year = LeaveDay.today().year

    init(context: HRFeatureContext, person: UUID) {
        self.context = context
        self.person = person
        write = SafeWrite { undo, key in
            await context.api.undoLeaveApproval(context.scope, key: key, undo)
        }
    }

    /// Takes one approval back. A refusal that means the row moved reads the list again.
    func undo(_ id: UUID, note: String) async {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let next = write.unconfirmedDraft ?? (text.isEmpty ? nil : LeaveUndo(id: id, note: text)) else { return }
        await write.send(next)
        if write.isSaved {
            await load()
        } else if case let .refused(problem) = write.phase {
            context.noteEmployeeProblem(problem)
            if problem.kind == .conflict {
                await load()
            }
        }
    }

    func load() async {
        moreProblem = nil
        await context.noteEmployeeProblem(balances.load {
            await context.api.teamLeaveBalances(context.scope, year: year).map { $0.balances(of: person) }
        })
        await context.noteEmployeeProblem(
            history.load { await context.api.employeeLeaveHistory(context.scope, employee: person, offset: 0) }
        )
    }

    func loadMore() async {
        guard !isLoadingMore, !history.isLoading, let shown = history.value, shown.hasMore else { return }
        isLoadingMore = true
        moreProblem = nil
        let result = await context.api.employeeLeaveHistory(context.scope, employee: person, offset: shown.items.count)
        isLoadingMore = false
        // The list was read again while this page was on its way.
        guard history.value == shown else { return }
        switch result {
        case let .success(page):
            history.replace(shown.adding(page))
        case let .failure(problem):
            moreProblem = problem
            context.noteEmployeeProblem(problem)
        }
    }
}
