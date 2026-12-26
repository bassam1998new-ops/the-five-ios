import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class AuditModel {
    let context: HRFeatureContext
    let log = LiveLoad<AuditPage>()
    private(set) var filter = AuditFilter()
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?
    /// Grows with every new question, so a late page is not added to another list.
    @ObservationIgnored private var generation = 0

    init(context: HRFeatureContext) {
        self.context = context
    }

    func load(fresh: Bool = false) async {
        generation += 1
        isLoadingMore = false
        moreProblem = nil
        let filter = filter
        await context.noteEmployeeProblem(
            log.load(fresh: fresh) { await context.api.auditTrail(context.scope, filter: filter) }
        )
    }

    func apply(_ next: AuditFilter) async {
        guard next != filter else { return }
        filter = next
        await load(fresh: true)
    }

    func loadMore() async {
        guard let shown = log.value, shown.hasMore, !isLoadingMore, !log.isLoading else { return }
        let asked = generation
        isLoadingMore = true
        moreProblem = nil
        let result = await context.api.auditTrail(context.scope, filter: filter, offset: shown.entries.count)
        guard asked == generation else { return }
        isLoadingMore = false
        switch result {
        case let .success(page):
            // New changes push older ones down a page, so the same entry can come twice.
            let known = Set(shown.entries.map(\.id))
            let added = page.entries.filter { !known.contains($0.id) }
            log.replace(AuditPage(entries: shown.entries + added, hasMore: page.hasMore && !added.isEmpty))
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
            if [.denied, .signedOut, .notAvailable].contains(problem.kind) {
                await log.load { .failure(problem) }
            } else {
                moreProblem = problem
            }
        }
    }
}
