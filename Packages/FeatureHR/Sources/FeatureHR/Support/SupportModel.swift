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
    /// Kept by case, so a reply still waiting to be checked survives leaving its page.
    @ObservationIgnored private var threads: [UUID: SupportThreadModel] = [:]

    init(context: HRFeatureContext) {
        self.context = context
    }

    func threadModel(for ticket: SupportTicket) -> SupportThreadModel {
        if let model = threads[ticket.id] {
            return model
        }
        let model = SupportThreadModel(context: context, ticket: ticket) { [weak self] in await self?.load() }
        threads[ticket.id] = model
        return model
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
    private let reload: @MainActor () async -> Void

    init(context: HRFeatureContext, reload: @escaping @MainActor () async -> Void) {
        self.context = context
        self.reload = reload
    }

    /// The server says what is too short or too long.
    var request: SupportRequest {
        SupportRequest(
            subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
            body: body.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, severity: severity
        )
    }

    func save() async -> Bool {
        let request = request
        let saved: UUID? = await write.run(context, reload: reload) { [context] in
            await context.api.createSupportTicket(context.scope, request)
        }
        return saved != nil
    }
}
