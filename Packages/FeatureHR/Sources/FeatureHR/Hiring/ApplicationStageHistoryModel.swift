import CoreNetwork
import Foundation
import Observation

/// Preserve the exact candidate and application revision strings from the current detail,
/// plus observed stage/timestamps. This is a fresh-read check, not a server CAS.
struct ApplicationStageSelection: Equatable, Sendable {
    let applicationID: UUID
    let candidateID: UUID
    let roleID: UUID
    let candidateStamp: String
    let applicationStamp: String
    let stage: HiringStage
    let enteredStageAt: Date
    let createdAt: Date

    init(candidate: HiringCandidate, application: HiringApplication) {
        applicationID = application.id
        candidateID = candidate.id
        roleID = application.roleID
        candidateStamp = candidate.stamp
        applicationStamp = application.stamp
        stage = application.stage
        enteredStageAt = application.enteredStageAt
        createdAt = application.createdAt
    }

    func matches(_ detail: HiringCandidateDetail) -> Bool {
        guard detail.candidate.id == candidateID, !detail.candidate.isArchived,
              detail.candidate.stamp == candidateStamp else { return false }
        let matches = detail.applications.filter { $0.id == applicationID }
        guard matches.count == 1, let application = matches.first, !application.isArchived else { return false }
        return application.roleID == roleID && application.stamp == applicationStamp && application.stage == stage
            && application.enteredStageAt == enteredStageAt && application.createdAt == createdAt
    }
}

@MainActor
@Observable
final class ApplicationStageHistoryModel {
    struct Snapshot: Equatable, Sendable {
        let events: [HiringStageEvent]
        let nextOffset: Int?
    }

    enum Phase: Equatable {
        case idle, loading, current(Snapshot), failed(APIProblem)
    }

    let selection: ApplicationStageSelection
    let pageSize: Int
    private(set) var phase = Phase.idle
    private(set) var isLoadingMore = false
    private(set) var isInvalidated = false
    private var visible = false
    @ObservationIgnored private let parent: CandidatesModel
    @ObservationIgnored private let parentEpoch: UUID
    @ObservationIgnored private var generation = UUID()

    init(parent: CandidatesModel, selection: ApplicationStageSelection, pageSize: Int = 50) {
        self.parent = parent
        parentEpoch = parent.accessEpoch
        self.selection = selection
        self.pageSize = min(100, max(1, pageSize))
        parent.context.onRetirement { [weak self] in self?.invalidate(APIProblem(.denied)) }
    }

    private var selectedNow: Bool {
        let context = parent.context
        guard !isInvalidated, parent.accessEpoch == parentEpoch,
              context.space == .management, context.has(.hiring),
              context.can(.management(.candidates)) || context.can(.management(.hiringPipeline)),
              parent.detail.problem == nil, !parent.detail.isLoading, let value = parent.detail.value
        else { return false }
        return selection.matches(value)
    }

    var canRetry: Bool {
        visible && parent.activeStageHistory === self && selectedNow
    }

    var snapshot: Snapshot? {
        guard canRetry, case let .current(value) = phase else { return nil }
        return value
    }

    func activate() async {
        guard !Task.isCancelled else { return }
        guard selectedNow else { invalidate(APIProblem(.denied)); return }
        if let previous = parent.activeStageHistory, previous !== self {
            previous.invalidate(APIProblem(.conflict))
        }
        parent.activeStageHistory = self
        visible = true
        await reload()
    }

    func pause() {
        generation = UUID()
        visible = false
        isLoadingMore = false
        phase = .idle
        if parent.activeStageHistory === self { parent.activeStageHistory = nil }
    }

    func invalidate(_ problem: APIProblem) {
        isInvalidated = true
        pause()
        phase = .failed(APIProblem(problem.kind))
    }

    func reload() async {
        guard canRetry, !Task.isCancelled else { return }
        let ticket = UUID()
        generation = ticket
        isLoadingMore = false
        phase = .loading
        guard let page = await readPage(offset: 0, ticket: ticket), current(ticket) else { return }
        phase = .current(Snapshot(events: page.events, nextOffset: page.nextOffset))
    }

    func more() async {
        guard !isLoadingMore, let previous = snapshot, let offset = previous.nextOffset,
              !Task.isCancelled else { return }
        let ticket = generation
        isLoadingMore = true
        defer { if generation == ticket { isLoadingMore = false } }
        guard let page = await readPage(offset: offset, ticket: ticket), current(ticket) else { return }
        guard !page.events.isEmpty, Set(previous.events.map(\.id)).isDisjoint(with: page.events.map(\.id)),
              let oldLast = previous.events.last, let first = page.events.first, oldLast.at >= first.at
        else { invalidate(APIProblem(.conflict)); return }
        phase = .current(Snapshot(events: previous.events + page.events, nextOffset: page.nextOffset))
    }

    private func current(_ ticket: UUID) -> Bool {
        guard generation == ticket, !Task.isCancelled else { return false }
        guard canRetry else {
            if visible { invalidate(APIProblem(.denied)) }
            return false
        }
        return true
    }

    private func readPage(offset: Int, ticket: UUID) async -> HiringStageHistoryPage? {
        guard current(ticket) else { return nil }
        // Fence even credential preparation and replay to this selected page/record.
        let api = parent.context.api.workToolsAdmitted { [weak self] in
            !Task.isCancelled && self?.generation == ticket && self?.canRetry == true
        }
        guard await verifySelection(api, ticket: ticket), current(ticket) else { return nil }
        let result = await api.applicationStageEvents(
            parent.scope, application: selection.applicationID, candidate: selection.candidateID,
            role: selection.roleID, limit: pageSize, offset: offset
        )
        guard current(ticket) else { return nil }
        switch result {
        case let .success(page):
            guard await verifySelection(api, ticket: ticket), current(ticket) else { return nil }
            return page
        case let .failure(problem):
            await fail(problem)
            return nil
        }
    }

    private func verifySelection(_ api: LiveAPI, ticket: UUID) async -> Bool {
        guard current(ticket) else { return false }
        let result = await api.stageHistoryCandidate(parent.scope, id: selection.candidateID)
        guard current(ticket) else { return false }
        switch result {
        case let .success(detail):
            guard selection.matches(detail) else {
                invalidate(APIProblem(.conflict))
                return false
            }
            return true
        case let .failure(problem):
            await fail(problem)
            return false
        }
    }

    private func fail(_ problem: APIProblem) async {
        phase = .failed(APIProblem(problem.kind))
        if problem.concernsSession { await parent.tell(problem) }
    }
}
