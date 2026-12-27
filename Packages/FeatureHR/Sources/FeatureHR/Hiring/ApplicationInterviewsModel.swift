import CoreNetwork
import Foundation
import Observation

/// Review only one candidate's exact application. The read supplies the write affordance for each interview.
struct ApplicationInterviewSelection: Equatable, Sendable {
    let candidateID: UUID
    let roleID: UUID
    let applicationID: UUID
}

/// Retain only the reviewed revision and action fields across an ambiguous send, not the candidate's contact data.
struct ApplicationInterviewDraft: Equatable, Sendable {
    let id: UUID
    let applicationID: UUID?
    let stamp: String
    let status: HiringInterview.Status
    let startsAt: Date?
    let endsAt: Date?
    let place: String?
    let change: HiringInterviewChange

    init(_ row: HiringInterview, change: HiringInterviewChange) {
        id = row.id
        applicationID = row.applicationID
        stamp = row.stamp
        status = row.status
        startsAt = row.startsAt
        endsAt = row.endsAt
        place = row.locationOrLink
        self.change = change
    }

    func matches(_ row: HiringInterview) -> Bool {
        id == row.id && applicationID == row.applicationID && !stamp.isEmpty && stamp == row.stamp && status == row
            .status
            && startsAt == row.startsAt && endsAt == row.endsAt && place == row.locationOrLink
    }

    func canApply(to row: HiringInterview, now: Date = Date()) -> Bool {
        guard row.status.isOpen, !row.isArchived else { return false }
        switch change {
        case .completed, .noShow:
            return row.canRecordOutcome && row.startsAt.map { $0 <= now } == true
        case .cancel:
            return row.canCancel
        case let .reschedule(start, end, location):
            return row.canReschedule && start > now && end > start && location.utf16.count <= 500
                && Self.isPlaceValid(location)
        }
    }

    static func isPlaceValid(_ text: String) -> Bool {
        guard text.contains("://") else { return true }
        guard let url = URLComponents(string: text), url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return false }
        return true
    }
}

@MainActor
@Observable
final class ApplicationInterviewsModel {
    struct Snapshot: Equatable, Sendable {
        let candidateName: String
        let editable: Bool
        let rows: [HiringInterview]
        let total: Int
        let consumedOffset: Int
        let rowOffsets: [UUID: Int]

        var hasMore: Bool { consumedOffset < total }
    }

    enum Phase: Equatable {
        case idle, loading, current(Snapshot), failed(APIProblem)
    }

    let selection: ApplicationInterviewSelection
    let pageSize: Int
    private(set) var phase = Phase.idle
    private(set) var isLoadingMore = false
    private(set) var isRetired = false
    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var displayOwner: UUID?
    @ObservationIgnored private var visibleCount = 0

    init(context: HRFeatureContext, selection: ApplicationInterviewSelection, pageSize: Int = 50) {
        self.context = context
        api = context.currentWorkAPI
        self.selection = selection
        self.pageSize = min(100, max(1, pageSize))
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    var hasRetired: Bool {
        isRetired || !context.isCurrent() || context.interviewIntentStore?.isRetired == true
    }

    var canChange: Bool { !hasRetired && context.interviewIntentStore?.admits(context) == true }

    func intent(_ id: UUID) -> InterviewIntent? {
        guard !hasRetired else { return nil }
        return context.interviewIntentStore?.existing(id, context: context)
    }

    var hasUnloadedIntent: Bool {
        guard let snapshot, !hasRetired else { return false }
        return context.interviewIntentStore?.hasUnloadedIntent(
            application: selection.applicationID, loaded: Set(snapshot.rows.map(\.id)), context: context
        ) == true
    }

    func isLocked(_ id: UUID) -> Bool { !canChange || intent(id)?.isLocked == true }

    var snapshot: Snapshot? {
        guard !hasRetired, case let .current(value) = phase else { return nil }
        return value
    }

    func interview(_ id: UUID) -> HiringInterview? {
        snapshot?.rows.first(where: { $0.id == id })
    }

    func allows(_ draft: ApplicationInterviewDraft) -> Bool {
        guard !isLocked(draft.id), !isLoadingMore, snapshot?.editable == true, let row = interview(draft.id),
              row.applicationID == selection.applicationID, draft.matches(row)
        else { return false }
        return draft.canApply(to: row)
    }

    /// Each pushed page owns its own read lease. A former page disappearing cannot retire the new page.
    func activate(owner: UUID) async {
        displayOwner = owner
        await load()
    }

    func deactivate(owner: UUID) {
        guard displayOwner == owner else { return }
        pause()
    }

    func load() async {
        guard !hasRetired, context.has(.hiring), context.space == .management,
              context.can(.management(.candidates)) || context.can(.management(.hiringPipeline))
        else {
            retire()
            return
        }
        let wanted = visibleCount
        let ticket = UUID()
        generation = ticket
        phase = .loading
        isLoadingMore = false
        guard let value = await readPage(offset: 0, ticket: ticket), current(ticket) else { return }
        phase = .current(value)
        for _ in 0 ..< 50 {
            guard let previous = snapshot, previous.consumedOffset < min(wanted, previous.total),
                  current(ticket) else { break }
            await more()
            guard let next = snapshot, next.consumedOffset > previous.consumedOffset else { break }
        }
    }

    func more() async {
        guard let previous = snapshot, previous.hasMore, !isLoadingMore else { return }
        let ticket = generation
        isLoadingMore = true
        defer { if generation == ticket { isLoadingMore = false } }
        guard let next = await readPage(offset: previous.consumedOffset, ticket: ticket),
              current(ticket) else { return }
        guard next.total == previous.total, previous.editable == next.editable,
              next.consumedOffset > previous.consumedOffset,
              Set(previous.rows.map(\.id)).isDisjoint(with: next.rows.map(\.id)),
              previous.rows.count + next.rows.count <= next.total
        else {
            phase = .failed(APIProblem(.conflict))
            return
        }
        phase = .current(Snapshot(
            candidateName: next.candidateName, editable: next.editable, rows: previous.rows + next.rows,
            total: next.total, consumedOffset: next.consumedOffset,
            rowOffsets: previous.rowOffsets.merging(next.rowOffsets) { first, _ in first }
        ))
        visibleCount = max(visibleCount, next.consumedOffset)
    }

    func submit(_ draft: ApplicationInterviewDraft) async {
        guard allows(draft),
              let intent = context.interviewIntentStore?.entry(draft.id, context: context) else { return }
        let ticket = generation
        await intent.submit(draft, selection: selection, context: context) { await self.verify($0, ticket: ticket) }
        await afterAttempt(intent, ticket: ticket)
    }

    func canRetry(_ id: UUID) -> Bool {
        guard !isLoadingMore, interview(id) != nil, let intent = intent(id),
              intent.write.unconfirmedDraft != nil, !intent.isSending, !intent.isRetired,
              intent.requiredSelection == nil || intent.requiredSelection == selection else { return false }
        return true
    }

    func retry(_ id: UUID) async {
        guard canRetry(id), let intent = intent(id) else { return }
        let ticket = generation
        await intent.retry(context: context) { await self.verify($0, ticket: ticket) }
        await afterAttempt(intent, ticket: ticket)
    }

    private func afterAttempt(_ intent: InterviewIntent, ticket: UUID) async {
        guard current(ticket) else { return }
        if let problem = intent.write.problem, problem.removesAccess {
            await fail(problem, ticket: ticket)
        } else {
            await load()
        }
    }

    private func verify(_ draft: ApplicationInterviewDraft, ticket: UUID) async -> Result<HiringInterview, APIProblem> {
        guard current(ticket), let offset = snapshot?.rowOffsets[draft.id] else {
            return .failure(APIProblem(.notFound))
        }
        guard let page = await readPage(offset: offset, ticket: ticket), current(ticket) else {
            return .failure(APIProblem(.unreachable))
        }
        guard let row = page.rows.first(where: { $0.id == draft.id }) else { return .failure(APIProblem(.notFound)) }
        guard page.editable else { return .failure(APIProblem(.denied)) }
        return .success(row)
    }

    /// Navigation/background drops read data, but not the one shared in-flight/uncertain write.
    func pause() {
        generation = UUID()
        displayOwner = nil
        phase = .idle
        isLoadingMore = false
    }

    func retire() {
        pause()
        isRetired = true
        visibleCount = 0
    }

    private func current(_ ticket: UUID) -> Bool {
        generation == ticket && !hasRetired && !Task.isCancelled
    }

    private func readPage(offset: Int, ticket: UUID) async -> Snapshot? {
        guard await candidate(ticket) != nil, current(ticket) else { return nil }
        let result = await api.hiringInterviews(
            context.scope, applicationID: selection.applicationID, limit: pageSize, offset: offset
        )
        guard current(ticket) else { return nil }
        switch result {
        case let .success(value):
            let rows = value.interviews
            guard rows
                .allSatisfy({ $0.applicationID == selection.applicationID && !$0.isArchived && !$0.stamp.isEmpty }),
                rows.count <= pageSize, offset >= 0, offset <= Int.max - pageSize,
                value.total >= offset, value.total - offset >= rows.count,
                Set(rows.map(\.id)).count == rows.count
            else {
                phase = .failed(APIProblem(.unreachable))
                return nil
            }
            guard let record = await candidate(ticket), current(ticket) else { return nil }
            return Snapshot(
                candidateName: record.name, editable: record.editable, rows: rows, total: value.total,
                consumedOffset: min(value.total, offset + pageSize),
                rowOffsets: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, offset) })
            )
        case let .failure(problem):
            await fail(problem, ticket: ticket)
            return nil
        }
    }

    private func candidate(_ ticket: UUID) async -> (name: String, editable: Bool)? {
        guard current(ticket) else { return nil }
        let result = await api.hiringCandidate(context.scope, id: selection.candidateID)
        guard current(ticket) else { return nil }
        switch result {
        case let .success(detail):
            let applications = detail.applications.filter { $0.id == selection.applicationID }
            guard detail.candidate.id == selection.candidateID, applications.count == 1,
                  let application = applications.first, application.roleID == selection.roleID
            else {
                phase = .failed(APIProblem(.notFound))
                return nil
            }
            return (detail.candidate.name, !detail.candidate.isArchived && !application.isArchived)
        case let .failure(problem):
            await fail(problem, ticket: ticket)
            return nil
        }
    }

    private func fail(_ problem: APIProblem, ticket: UUID) async {
        guard current(ticket) else { return }
        phase = .failed(APIProblem(problem.kind))
        if [.signedOut, .updateRequired].contains(problem.kind) { context.interviewIntentStore?.retire() }
        if problem.concernsSession { context.report(problem) }
    }
}

extension CandidatesModel {
    func applicationInterviewHistory(candidate: UUID, application: HiringApplication) -> ApplicationInterviewsModel {
        let selection = ApplicationInterviewSelection(
            candidateID: candidate, roleID: application.roleID, applicationID: application.id
        )
        if let existing = applicationInterviewModels[application.id], existing.selection == selection,
           !existing.hasRetired
        {
            return existing
        }
        applicationInterviewModels[application.id]?.retire()
        let history = ApplicationInterviewsModel(context: interviews.context, selection: selection)
        applicationInterviewModels[application.id] = history
        return history
    }
}
