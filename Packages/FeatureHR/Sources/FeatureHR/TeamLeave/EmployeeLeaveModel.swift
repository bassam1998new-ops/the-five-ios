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
    private(set) var isLoadingMore = false
    /// Why the next page did not arrive.
    private(set) var moreProblem: APIProblem?
    @ObservationIgnored private let year = LeaveDay.today().year

    init(context: HRFeatureContext, person: UUID) {
        self.context = context
        self.person = person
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
