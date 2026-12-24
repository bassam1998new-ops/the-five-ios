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
        moreProblem = nil
        let status = fixed ?? filter
        let problem = await runs.load(fresh: fresh) {
            await context.api.payrollRuns(context.scope, status: status, page: 1, limit: pageSize)
        }
        await note(problem)
    }

    func loadMore() async {
        guard let shown = runs.value, shown.hasMore, !isLoadingMore, !runs.isLoading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let status = fixed ?? filter
        let result = await context.api.payrollRuns(
            context.scope, status: status, page: shown.page + 1, limit: pageSize
        )
        // The filter or the list changed while this page was on its way.
        guard status == (fixed ?? filter), runs.value == shown else { return }
        switch result {
        case let .success(next):
            let known = Set(shown.items.map(\.id))
            runs.replace(PayrollRunsPage(
                items: shown.items + next.items.filter { !known.contains($0.id) },
                page: next.page, hasMore: next.hasMore
            ))
            moreProblem = nil
        case let .failure(problem):
            moreProblem = problem
            await note(problem)
        }
    }

    func loadCurrency() async {
        let problem = await currency.load {
            await context.api.payrollHub(context.scope).map(\.currency)
        }
        await note(problem)
    }

    func create() async {
        guard !write.isSending, write.unconfirmedDraft == nil, let currency = currency.value else { return }
        write.retire()
        await write.send(PayrollNewRun(period: period, currency: currency))
        if write.isSaved {
            await load()
        } else {
            await note(write.problem)
        }
    }

    private func note(_ problem: APIProblem?) async {
        guard context.payrollProblem(problem), let problem else { return }
        session.retire()
        await runs.load(fresh: true) { .failure(problem) }
        await currency.load(fresh: true) { .failure(problem) }
    }
}
