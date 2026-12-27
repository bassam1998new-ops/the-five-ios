import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class PayrollRunsModel {
    let context: HRFeatureContext
    /// Set on the history page, which shows paid runs only.
    let fixed: PayrollStatus?
    var filter: PayrollStatus?
    let runs = LiveLoad<PayrollRunsPage>()
    /// The workspace currency, needed to create a run.
    let currency = LiveLoad<String>()
    var period: String
    let months: [String]
    private(set) var moreProblem: APIProblem?
    private(set) var isLoadingMore = false
    @ObservationIgnored let session: PayrollSession
    private let pageSize: Int

    init(context: HRFeatureContext, fixed: PayrollStatus? = nil, pageSize: Int = 25, today: Date = Date()) {
        self.context = context
        self.fixed = fixed
        self.pageSize = pageSize
        session = PayrollSession.of(context)
        months = Self.months(around: today)
        period = session.create.unconfirmedDraft?.period ?? months[1]
        session.follow { [weak self] in self?.retireDisplay() }
    }

    var write: SafeWrite<PayrollNewRun, PayrollRunReceipt> {
        session.create
    }

    var monthAlreadyExists: Bool {
        write.problem?.kind == .conflict
    }

    /// Next month first, then this month and the eleven before it.
    static func months(around date: Date) -> [String] {
        let parts = LeaveDay.today(now: date).key.split(separator: "-").compactMap { Int($0) }
        let current = parts[0] * 12 + parts[1] - 1
        return (-1 ... 11).map { back in
            let count = current - back
            return String(format: "%04d-%02d", count / 12, count % 12 + 1)
        }
    }

    func load(fresh: Bool = false) async {
        guard session.isCurrent, context.has(.payroll) else { return }
        moreProblem = nil
        let status = fixed ?? filter
        let problem = await runs.load(fresh: fresh || runs.value != nil) {
            await session.read.runs(status: status, page: 1, limit: pageSize)
        }
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled else { return }
        await note(problem)
    }

    func loadMore() async {
        guard session.isCurrent, context.has(.payroll), let shown = runs.value,
              shown.hasMore, moreProblem == nil, !isLoadingMore, !runs.isLoading, runs.problem == nil else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let status = fixed ?? filter
        let result = await session.read.runs(status: status, page: shown.page + 1, limit: pageSize)
        // The filter, authority or list changed while this page was on its way.
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled,
              status == (fixed ?? filter), runs.value == shown else { return }
        switch result {
        case let .success(next):
            let known = Set(shown.items.map(\.id))
            guard known.isDisjoint(with: next.items.map(\.id)),
                  shown.total == nil || next.total == nil || shown.total == next.total,
                  !next.items.isEmpty
            else {
                moreProblem = APIProblem(.conflict)
                return
            }
            runs.replace(PayrollRunsPage(
                items: shown.items + next.items, page: next.page, hasMore: next.hasMore, total: next.total
            ))
            moreProblem = nil
        case let .failure(problem):
            moreProblem = problem
            await note(problem)
        }
    }

    func loadCurrency() async {
        guard session.isCurrent, context.has(.payroll) else { return }
        let problem = await currency.load(fresh: true) { await session.read.hub().map(\.currency) }
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled else { return }
        await note(problem)
    }

    func create() async {
        guard session.isCurrent, context.has(.payroll), !write.isSending,
              write.unconfirmedDraft == nil, let currency = currency.value else { return }
        write.retire()
        await write.send(PayrollNewRun(period: period, currency: currency))
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled else { return }
        if write.isSaved {
            await load()
        } else {
            await note(write.problem)
        }
    }

    private func retireDisplay() {
        runs.retire(APIProblem(.notAvailable))
        currency.retire(APIProblem(.notAvailable))
        period = months[1]
        filter = nil
        moreProblem = nil
        isLoadingMore = false
    }

    private func note(_ problem: APIProblem?) async {
        guard context.payrollProblem(problem), let problem else { return }
        session.retire()
        runs.retire(problem)
        currency.retire(problem)
    }
}
