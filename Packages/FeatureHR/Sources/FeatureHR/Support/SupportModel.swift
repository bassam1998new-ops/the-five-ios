import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class SupportModel {
    let context: HRFeatureContext
    let tickets = LiveLoad<SupportTicketPage>()
    @ObservationIgnored private let access: BusinessPageAccess
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var nextOffset = 0
    /// Kept by case, so a reply still waiting to be checked survives leaving its page.
    @ObservationIgnored private var threads: [UUID: SupportThreadModel] = [:]

    init(context: HRFeatureContext) {
        self.context = context
        access = context.businessAccess(.support)
        context.onRetirement { [weak self] in self?.retire() }
    }

    func threadModel(for ticket: SupportTicket) -> SupportThreadModel {
        threadModel(id: ticket.id)
    }

    func threadModel(id: UUID) -> SupportThreadModel {
        if let model = threads[id] { return model }
        let model = SupportThreadModel(context: context, id: id) { [weak self] in await self?.load() }
        if context.has(.support) { threads[id] = model }
        return model
    }

    func load() async {
        guard context.has(.support) else { return }
        generation = UUID()
        let asked = generation
        let showedAll = tickets.value?.canViewAll == true
        isLoadingMore = false
        moreProblem = nil
        nextOffset = 0
        // Do not expose yesterday's all-company case list while today's authority is unverified.
        let problem = await tickets.load(fresh: true) { await access.supportTickets(offset: 0) }
        guard context.has(.support), generation == asked, !Task.isCancelled else { return }
        context.noteBusinessProblem(problem)
        if let page = tickets.value {
            nextOffset = page.tickets.count
            if showedAll, !page.canViewAll {
                retireThreads()
            } else if !page.hasMore {
                let ids = Set(page.tickets.map(\.id))
                let removed = threads.keys.filter { !ids.contains($0) }
                for id in removed {
                    threads.removeValue(forKey: id)?.retire()
                }
            }
        } else if let problem, problem.endsBusinessRead {
            retireThreads()
        }
    }

    func loadMore() async {
        guard context.has(.support), let shown = tickets.value, shown.hasMore, tickets.problem == nil,
              !tickets.isLoading, !isLoadingMore else { return }
        let asked = generation
        let offset = nextOffset
        isLoadingMore = true
        moreProblem = nil
        defer {
            if generation == asked { isLoadingMore = false }
        }
        let result = await access.supportTickets(offset: offset)
        guard context.has(.support), generation == asked, tickets.value == shown, !Task.isCancelled else { return }
        switch result {
        case let .success(next):
            // An answer scoped differently from the first page must replace the old query, not join it.
            guard next.canViewAll == shown.canViewAll else {
                retireThreads()
                nextOffset = 0
                tickets.retire(APIProblem(.conflict))
                return
            }
            nextOffset += next.tickets.count
            let known = Set(shown.tickets.map(\.id))
            tickets.replace(SupportTicketPage(
                tickets: shown.tickets + next.tickets.filter { !known.contains($0.id) },
                canViewAll: next.canViewAll, hasMore: next.hasMore
            ))
        case let .failure(problem):
            context.noteBusinessProblem(problem)
            if problem.endsBusinessRead {
                retireThreads()
                nextOffset = 0
                tickets.retire(problem)
            } else {
                moreProblem = problem
            }
        }
    }

    private func retireThreads() {
        threads.values.forEach { $0.retire() }
        threads = [:]
    }

    private func retire() {
        generation = UUID()
        nextOffset = 0
        tickets.retire(APIProblem(.notAvailable))
        retireThreads()
        isLoadingMore = false
        moreProblem = nil
    }
}

@MainActor
@Observable
final class SupportFormModel: Identifiable {
    let context: HRFeatureContext
    private(set) var write = OnceWrite()
    @ObservationIgnored private let access: BusinessPageAccess
    var subject = ""
    var body = ""
    var kind = SupportKind.bug
    var severity = SupportSeverity.normal
    private let reload: @MainActor () async -> Void

    init(context: HRFeatureContext, reload: @escaping @MainActor () async -> Void) {
        self.context = context
        self.reload = reload
        access = context.businessAccess(.support)
        context.onRetirement { [weak self] in self?.retire() }
    }

    /// The server says what is too short or too long.
    var request: SupportRequest {
        SupportRequest(
            subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
            body: body.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, severity: severity
        )
    }

    func save() async -> Bool {
        guard context.has(.support), !write.isLocked else { return false }
        let sending = write
        let request = request
        let submit: @MainActor () async -> Result<UUID, APIProblem> = { [access] in
            await access.createSupportTicket(request)
        }
        let saved: UUID? = await sending.run(
            context, reload: { [weak self] in
                guard let self, context.has(.support), write === sending else { return }
                await reload()
            }, submit
        )
        return context.has(.support) && write === sending && !Task.isCancelled && saved != nil
    }

    private func retire() {
        write = OnceWrite()
        subject = ""
        body = ""
        kind = .bug
        severity = .normal
    }
}
