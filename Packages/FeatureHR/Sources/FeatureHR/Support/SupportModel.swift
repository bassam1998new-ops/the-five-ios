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
    /// A sheet can close without losing an action whose answer has not arrived.
    private(set) var currentForm: SupportFormModel?

    init(context: HRFeatureContext) {
        self.context = context
        access = context.businessAccess(.support)
        context.onRetirement { [weak self] in self?.retire() }
    }

    var isSendingTicket: Bool {
        currentForm?.isSending == true
    }

    var hasUnconfirmedTicket: Bool {
        currentForm?.write.phase == .unconfirmed
    }

    func formForNewTicket() -> SupportFormModel? {
        guard context.has(.support) else { return nil }
        if let currentForm, currentForm.hasPendingAction { return currentForm }
        currentForm?.retire()
        let form = SupportFormModel(context: context) { [weak self] in await self?.load() }
        currentForm = form
        return form
    }

    func dismissForm(_ form: SupportFormModel) {
        guard currentForm === form, !form.hasPendingAction else { return }
        form.retire()
        currentForm = nil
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
        currentForm?.retire()
        currentForm = nil
        isLoadingMore = false
        moreProblem = nil
    }
}

@MainActor
@Observable
final class SupportFormModel: Identifiable {
    let context: HRFeatureContext
    let write = OnceWrite()
    @ObservationIgnored private let access: BusinessPageAccess
    private var retired = false
    private var submitting = false
    private var completed = false
    private var draftSubject = ""
    private var draftBody = ""
    private var draftKind = SupportKind.bug
    private var draftSeverity = SupportSeverity.normal
    private let reload: @MainActor () async -> Void

    /// SwiftUI can deliver a field change after a form was locked; keep its displayed draft exact too.
    var subject: String {
        get { draftSubject }
        set { if canEditDraft { draftSubject = newValue } }
    }

    var body: String {
        get { draftBody }
        set { if canEditDraft { draftBody = newValue } }
    }

    var kind: SupportKind {
        get { draftKind }
        set { if canEditDraft { draftKind = newValue } }
    }

    var severity: SupportSeverity {
        get { draftSeverity }
        set { if canEditDraft { draftSeverity = newValue } }
    }

    init(context: HRFeatureContext, reload: @escaping @MainActor () async -> Void) {
        self.context = context
        self.reload = reload
        access = context.businessAccess(.support)
        context.onRetirement { [weak self] in self?.retire() }
    }

    var isAdmitted: Bool {
        !retired && context.has(.support)
    }

    var isSending: Bool {
        submitting || write.isSending
    }

    var hasPendingAction: Bool {
        isSending || write.phase == .unconfirmed
    }

    private var canEditDraft: Bool {
        isAdmitted && !submitting && !completed && !write.isLocked && !write.savedEarlier
    }

    /// The server says what is too short or too long.
    var request: SupportRequest {
        SupportRequest(
            subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
            body: body.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, severity: severity
        )
    }

    func save() async -> Bool {
        guard canEditDraft else { return false }
        submitting = true
        defer { submitting = false }
        let request = request
        let saved: UUID? = await write.runReviewed(context, reload: reload) { [weak self, access] key in
            guard self?.isAdmitted == true else { return .failure(APIProblem(.signedOut)) }
            let result = await access.createSupportTicket(key: key, request)
            if case let .failure(problem) = result, problem.kind == .keyReused {
                // A key conflict does not establish whether the earlier, possibly saved intent exists.
                return .failure(APIProblem(.outcomeUnknown))
            }
            return result
        }
        guard isAdmitted else { return false }
        if saved != nil { completed = true }
        return completed && !Task.isCancelled
    }

    func retire() {
        retired = true
        write.retireReviewed()
        draftSubject = ""
        draftBody = ""
        draftKind = .bug
        draftSeverity = .normal
    }
}
