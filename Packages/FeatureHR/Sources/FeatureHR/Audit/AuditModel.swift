import CoreNetwork
import DesignSystem
import Foundation
import Observation

/// Offset counts rows consumed from the server, not unique rows on screen. Newer changes can
/// shift the next page; duplicates do not mean that the rest of the history is empty.
struct AuditPagination {
    private(set) var nextOffset = 0

    mutating func first(_ page: AuditPage) -> AuditPage {
        nextOffset = 0
        return append(page, to: AuditPage(entries: [], hasMore: true))
    }

    mutating func append(_ page: AuditPage, to shown: AuditPage) -> AuditPage {
        nextOffset += page.entries.count
        var seen = Set(shown.entries.map(\.id))
        let added = page.entries.filter { seen.insert($0.id).inserted }
        return AuditPage(entries: shown.entries + added, hasMore: page.hasMore && !page.entries.isEmpty)
    }
}

@MainActor
@Observable
final class AuditModel {
    let context: HRFeatureContext
    let log = LiveLoad<AuditPage>()
    private(set) var filter = AuditFilter()
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?
    @ObservationIgnored private var pagination = AuditPagination()
    /// Grows with every new question, so a late page is not added to another list.
    @ObservationIgnored private var generation = 0

    init(context: HRFeatureContext) {
        self.context = context
    }

    func load(fresh: Bool = false) async {
        generation += 1
        let asked = generation
        isLoadingMore = false
        moreProblem = nil
        if fresh { pagination = AuditPagination() }
        let filter = filter
        let problem = await log.load(fresh: fresh) { await context.api.auditTrail(context.scope, filter: filter) }
        context.noteEmployeeProblem(problem)
        guard asked == generation, !Task.isCancelled else { return }
        if let problem, problem.kind == .updateRequired {
            pagination = AuditPagination()
            await log.load(fresh: true) { .failure(problem) }
        } else if log.problem == nil, let page = log.value {
            log.replace(pagination.first(page))
        } else if log.value == nil {
            pagination = AuditPagination()
        }
    }

    func apply(_ next: AuditFilter) async {
        guard next != filter else { return }
        filter = next
        await load(fresh: true)
    }

    func loadMore() async {
        guard let shown = log.value, shown.hasMore, log.problem == nil, !isLoadingMore, !log.isLoading else { return }
        let asked = generation
        isLoadingMore = true
        moreProblem = nil
        let result = await context.api.auditTrail(context.scope, filter: filter, offset: pagination.nextOffset)
        guard asked == generation else { return }
        isLoadingMore = false
        guard !Task.isCancelled else { return }
        switch result {
        case let .success(page):
            log.replace(pagination.append(page, to: shown))
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
            if [.denied, .signedOut, .notFound, .notAvailable, .updateRequired].contains(problem.kind) {
                pagination = AuditPagination()
                await log.load(fresh: true) { .failure(problem) }
            } else {
                moreProblem = problem
            }
        }
    }

    /// Search only what has already been returned and rendered by this authorized query.
    /// Do not query guessed server parameters or reveal raw IDs/codes/metadata.
    func rows(_ page: AuditPage, search: String) -> [AuditEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return page.entries }
        let copy = AuditCopy(language: context.language)
        return page.entries.filter { entry in
            [copy.title(entry), copy.actor(entry), copy.time(entry.at), entry.summary].compactMap(\.self)
                .contains { value in
                    value.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                locale: context.language.locale) != nil
                }
        }
    }

    /// The detail owns only an ID. A revoked, failed or replaced query must not preserve a row snapshot.
    func entry(_ id: String) -> AuditEntry? {
        guard log.problem == nil, !log.isLoading else { return nil }
        return log.value?.entries.first { $0.id == id }
    }
}
