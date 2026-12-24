import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class SupportModel {
    let context: HRFeatureContext
    let tickets = LiveLoad<SupportTicketPage>()
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?

    init(context: HRFeatureContext) {
        self.context = context
    }

    func load() async {
        moreProblem = nil
        await context.noteEmployeeProblem(
            tickets.load { [context] in await context.api.supportTickets(context.scope, offset: 0) }
        )
    }

    func loadMore() async {
        guard let shown = tickets.value, shown.hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        moreProblem = nil
        defer { isLoadingMore = false }
        switch await context.api.supportTickets(context.scope, offset: shown.tickets.count) {
        case let .success(next):
            guard tickets.value == shown else { return }
            let known = Set(shown.tickets.map(\.id))
            tickets.replace(SupportTicketPage(
                tickets: shown.tickets + next.tickets.filter { !known.contains($0.id) },
                canViewAll: next.canViewAll, hasMore: next.hasMore
            ))
        case let .failure(problem):
            moreProblem = problem
            context.noteEmployeeProblem(problem)
        }
    }
}

@MainActor
@Observable
final class SupportFormModel: Identifiable {
    let context: HRFeatureContext
    let write = OnceWrite()
    var subject = ""
    var body = ""
    var kind = SupportKind.bug
    var severity = SupportSeverity.normal
    private(set) var errorKey: String?
    private let reload: @MainActor () async -> Void

    init(context: HRFeatureContext, reload: @escaping @MainActor () async -> Void) {
        self.context = context
        self.reload = reload
    }

    var request: SupportRequest? {
        let subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3 ... 200).contains(subject.utf16.count), (5 ... 4000).contains(body.utf16.count) else { return nil }
        return SupportRequest(subject: subject, body: body, kind: kind, severity: severity)
    }

    func save() async -> Bool {
        guard let request else {
            let count = subject.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count
            errorKey = (3 ... 200).contains(count) ? "error.body" : "error.subject"
            return false
        }
        errorKey = nil
        let saved: UUID? = await write.run(context, reload: reload) { [context] in
            await context.api.createSupportTicket(context.scope, request)
        }
        return saved != nil
    }
}
