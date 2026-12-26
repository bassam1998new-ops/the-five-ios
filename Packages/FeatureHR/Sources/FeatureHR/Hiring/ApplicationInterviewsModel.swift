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
    let stamp: String
    let status: HiringInterview.Status
    let startsAt: Date?
    let endsAt: Date?
    let place: String?
    let change: HiringInterviewChange

    init(_ row: HiringInterview, change: HiringInterviewChange) {
        id = row.id
        stamp = row.stamp
        status = row.status
        startsAt = row.startsAt
        endsAt = row.endsAt
        place = row.locationOrLink
        self.change = change
    }

    func matches(_ row: HiringInterview) -> Bool {
        id == row.id && !stamp.isEmpty && stamp == row.stamp && status == row.status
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
    }

    enum Phase: Equatable {
        case idle, loading, current(Snapshot), failed(APIProblem)
    }

    enum Notice: Equatable {
        case confirmed, earlierReceipt, changed, observed, unavailable
    }

    let selection: ApplicationInterviewSelection
    let write: SafeWrite<ApplicationInterviewDraft, HiringInterview>
    let pageSize: Int
    private(set) var phase = Phase.idle
    private(set) var isLoadingMore = false
    private(set) var isChecking = false
    private(set) var notice: Notice?
    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private var generation = UUID()

    init(context: HRFeatureContext, selection: ApplicationInterviewSelection, pageSize: Int = 50) {
        self.context = context
        self.selection = selection
        self.pageSize = min(100, max(1, pageSize))
        write = SafeWrite { [context] draft, key in
            let result = await context.api.updateHiringInterview(
                context.scope, key: key, id: draft.id, application: selection.applicationID, draft.change
            )
            return result.flatMap { receipt in
                draft.change.isApplied(to: receipt) ? .success(receipt) : .failure(APIProblem(.unreachable))
            }
        }
    }

    var snapshot: Snapshot? {
        guard case let .current(value) = phase else { return nil }
        return value
    }

    var isLocked: Bool {
        isChecking || write.isSending || write.unconfirmedDraft != nil
    }

    func interview(_ id: UUID) -> HiringInterview? {
        snapshot?.rows.first(where: { $0.id == id })
    }

    func allows(_ draft: ApplicationInterviewDraft) -> Bool {
        guard !isLocked, !isLoadingMore, snapshot?.editable == true, let row = interview(draft.id),
              row.applicationID == selection.applicationID, draft.matches(row)
        else { return false }
        return draft.canApply(to: row)
    }

    func load() async {
        let ticket = UUID()
        generation = ticket
        phase = .loading
        isLoadingMore = false
        isChecking = false
        guard let value = await readPage(offset: 0, ticket: ticket), current(ticket) else { return }
        phase = .current(value)
        if notice == nil, write.isSaved {
            if case .savedEarlier = write.phase { notice = .earlierReceipt } else { notice = .confirmed }
        }
    }

    func more() async {
        guard let previous = snapshot, previous.rows.count < previous.total, !isLoadingMore,
              !isChecking, !write.isSending else { return }
        let ticket = generation
        isLoadingMore = true
        defer { if current(ticket) { isLoadingMore = false } }
        guard let next = await readPage(offset: previous.rows.count, ticket: ticket), current(ticket) else { return }
        guard next.total == previous.total, previous.editable == next.editable,
              !next.rows.isEmpty, Set(previous.rows.map(\.id)).isDisjoint(with: next.rows.map(\.id)),
              previous.rows.count + next.rows.count <= next.total
        else {
            phase = .failed(APIProblem(.conflict))
            return
        }
        phase = .current(Snapshot(
            candidateName: next.candidateName, editable: next.editable, rows: previous.rows + next.rows,
            total: next.total
        ))
    }

    /// An explicit confirmation is only good for the row reviewed. No CAS field is available in PATCH.
    func submit(_ draft: ApplicationInterviewDraft) async {
        guard allows(draft) else { return }
        await confirmCurrent(draft, retry: false)
    }

    /// An ambiguous action can only resend the same key and body, and only if the review is still current.
    func retry() async {
        guard let draft = write.unconfirmedDraft, !isChecking, !write.isSending, !isLoadingMore else { return }
        await confirmCurrent(draft, retry: true)
    }

    private func confirmCurrent(_ draft: ApplicationInterviewDraft, retry: Bool) async {
        guard let value = snapshot, let index = value.rows.firstIndex(where: { $0.id == draft.id }) else {
            notice = .unavailable
            return
        }
        let ticket = generation
        isChecking = true
        notice = nil
        defer { if current(ticket) { isChecking = false } }
        let offset = index / pageSize * pageSize
        guard let page = await readPage(offset: offset, ticket: ticket), current(ticket) else { return }
        guard let row = page.rows.first(where: { $0.id == draft.id }) else {
            notice = .changed
            await load()
            return
        }
        if retry, draft.change.isApplied(to: row) {
            // A matching current state is not an acknowledgement of this request.
            notice = .observed
            await load()
            return
        }
        guard page.editable, draft.matches(row), draft.canApply(to: row) else {
            notice = .changed
            await load()
            return
        }
        let receipt = retry ? await write.retry() : await write.send(draft)
        guard current(ticket) else { return }
        await readAfterSend(receipt, draft: draft)
    }

    private func readAfterSend(_ receipt: HiringInterview?, draft: ApplicationInterviewDraft) async {
        if let receipt {
            notice = receipt.applicationID == selection.applicationID && draft.change.isApplied(to: receipt)
                ? .confirmed : .unavailable
        } else if write.isSaved {
            notice = .earlierReceipt
        } else if let problem = write.problem, problem.removesAccess {
            await report(problem)
            return
        }
        await load()
    }

    /// Navigation/background drops read data. One in-flight/uncertain key remains only in this workspace.
    func pause() {
        generation = UUID()
        phase = .idle
        isLoadingMore = false
        isChecking = false
        notice = nil
        write.clear()
    }

    func retire() {
        pause()
        write.retire()
    }

    private func current(_ ticket: UUID) -> Bool {
        generation == ticket && !Task.isCancelled
    }

    private func readPage(offset: Int, ticket: UUID) async -> Snapshot? {
        guard await candidate(ticket) != nil, current(ticket) else { return nil }
        let result = await context.api.hiringInterviews(
            context.scope, applicationID: selection.applicationID, limit: pageSize, offset: offset
        )
        guard current(ticket) else { return nil }
        switch result {
        case let .success(value):
            let rows = value.interviews
            guard rows
                .allSatisfy({ $0.applicationID == selection.applicationID && !$0.isArchived && !$0.stamp.isEmpty }),
                rows.count <= pageSize, value.total >= offset + rows.count,
                Set(rows.map(\.id)).count == rows.count,
                !rows.isEmpty || offset == value.total
            else {
                phase = .failed(APIProblem(.unreachable))
                return nil
            }
            guard let record = await candidate(ticket), current(ticket) else { return nil }
            return Snapshot(candidateName: record.name, editable: record.editable, rows: rows, total: value.total)
        case let .failure(problem):
            await fail(problem, ticket: ticket)
            return nil
        }
    }

    private func candidate(_ ticket: UUID) async -> (name: String, editable: Bool)? {
        let result = await context.api.hiringCandidate(context.scope, id: selection.candidateID)
        guard current(ticket) else { return nil }
        switch result {
        case let .success(detail):
            let applications = detail.applications.filter { $0.id == selection.applicationID }
            guard detail.candidate.id == selection.candidateID, applications.count == 1,
                  let application = applications.first, application.roleID == selection.roleID
            else {
                phase = .failed(APIProblem(.notFound))
                notice = nil
                write.retire()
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
        if problem.removesAccess || problem.kind == .notFound {
            notice = nil
            write.retire()
        }
        if problem.concernsSession { context.report(problem) }
    }

    private func report(_ problem: APIProblem) async {
        let ticket = generation
        await fail(problem, ticket: ticket)
    }
}

extension CandidatesModel {
    func applicationInterviewHistory(candidate: UUID, application: HiringApplication) -> ApplicationInterviewsModel {
        let selection = ApplicationInterviewSelection(
            candidateID: candidate, roleID: application.roleID, applicationID: application.id
        )
        if let existing = applicationInterviewModels[application.id], existing.selection == selection {
            return existing
        }
        applicationInterviewModels[application.id]?.retire()
        let history = ApplicationInterviewsModel(context: interviews.context, selection: selection)
        applicationInterviewModels[application.id] = history
        return history
    }
}
