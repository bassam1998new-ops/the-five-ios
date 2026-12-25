import CoreAuth
import CoreNetwork
import Foundation
import Observation

struct DecisionDraft: Equatable, Sendable {
    let verdict: ApprovalVerdict
    let note: String?
}

/// The inbox or the team leave list, with one safe decision per request.
///
/// A request whose decision is not confirmed is kept here even when a reload no longer lists it,
/// so it can still be checked with the same key.
@MainActor
@Observable
final class ApprovalsModel {
    enum Source: Sendable {
        case inbox
        case teamLeave
    }

    enum Notice: Equatable {
        case decided(ApprovalItem.ID, ApprovalVerdict)
        case asked(ApprovalItem.ID)
        /// The approval was taken back.
        case withdrawn(ApprovalItem.ID)
        /// Someone else got there first, or the request was withdrawn.
        case gone(ApprovalItem.ID, String?)
    }

    typealias Write = SafeWrite<DecisionDraft, DecisionReceipt>

    let source: Source
    let load = LiveLoad<[ApprovalItem]>()
    var query = ""
    /// Inbox only. Nil shows every type.
    var kind: ApprovalItem.Kind?
    /// Team leave only. Nil shows every status.
    var status: TeamLeaveRequest.Status?
    private(set) var writes: [ApprovalItem.ID: Write] = [:]
    var asks: [ApprovalItem.ID: Ask] = [:]
    private(set) var notice: Notice?
    /// Paid months that need a payroll revision. Stays until this page goes away.
    private(set) var payrollMonths: [String] = []
    private var held: [ApprovalItem.ID: ApprovalItem] = [:]
    /// The decision last sent for a row, for its progress label.
    private(set) var sent: [ApprovalItem.ID: ApprovalVerdict] = [:]
    /// The receipt or proof of a transport or accommodation request.
    let requestProof: RemoteFilePreview
    /// Taking back an approval from the team list.
    let withdrawal: SafeWrite<LeaveUndo, UUID>

    /// The server offers the photos and videos sent for a correction.
    @ObservationIgnored let opensProof: Bool
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored let report: @MainActor (APIProblem) -> Void

    init(
        source: Source, api: LiveAPI, scope: SessionScope, opensProof: Bool = false,
        report: @escaping @MainActor (APIProblem) -> Void
    ) {
        self.opensProof = opensProof
        self.source = source
        self.api = api
        self.scope = scope
        self.report = report
        withdrawal = .leaveWithdrawal(api: api, scope: scope)
        requestProof = RemoteFilePreview(api: api, scope: scope, report: report)
    }

    convenience init(source: Source, context: HRFeatureContext) {
        self.init(
            source: source, api: context.api, scope: context.scope,
            opensProof: context.has(.correctionProof), report: context.report
        )
    }

    static func noteLimit(_ kind: ApprovalItem.Kind) -> Int {
        switch kind {
        case .leave, .service: 1000
        case .attendance: 500
        case .details: 300
        }
    }

    var unconfirmed: [ApprovalItem] {
        held.values.filter { writes[$0.id]?.unconfirmedDraft != nil || asks[$0.id]?.unconfirmedDraft != nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The rows under the filters, newest first, without the ones waiting to be checked.
    var rows: [ApprovalItem] {
        let waiting = Set(unconfirmed.map(\.id))
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (load.value ?? []).filter { item in
            !waiting.contains(item.id) && (kind == nil || item.id.kind == kind)
                && (text.isEmpty || item.number.localizedCaseInsensitiveContains(text)
                    || item.personName?.localizedStandardContains(text) == true)
        }
    }

    func count(_ kind: ApprovalItem.Kind?) -> Int {
        (load.value ?? []).filter { kind == nil || $0.id.kind == kind }.count
    }

    func item(_ id: ApprovalItem.ID) -> ApprovalItem? {
        load.value?.first { $0.id == id } ?? held[id]
    }

    func reload(fresh: Bool = false) async {
        let source = source
        let status = status
        let problem = await load.load(fresh: fresh) { [api, scope] in
            switch source {
            case .inbox: await api.approvalInbox(scope)
            case .teamLeave: await api.teamLeave(scope, status: status)
            }
        }
        guard let problem else { return }
        tell(problem)
        if problem.kind == .denied || problem.kind == .signedOut {
            forget()
        }
    }

    /// Does nothing when the person may not decide this row or a decision on it is already open.
    func decide(_ id: ApprovalItem.ID, _ verdict: ApprovalVerdict, note: String = "") async {
        guard let item = item(id), item.canDecide, verdict == .reject || !item.needsWitness,
              asks[id]?.isSending != true, asks[id]?.unconfirmedDraft == nil
        else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf16.count <= Self.noteLimit(id.kind), verdict == .approve || !text.isEmpty else { return }
        let write = writes[id] ?? makeWrite(id)
        guard !write.isSending, write.unconfirmedDraft == nil else { return }
        writes[id] = write
        held[id] = item
        notice = nil
        sent[id] = verdict
        await write.send(DecisionDraft(verdict: verdict, note: text.isEmpty ? nil : text))
    }

    func withdraw(_ id: UUID, note: String) async {
        await withdrawal.withdraw(id, note: note, report: tell) { await readAfterWithdrawal(id) }
    }

    /// Reads the list again, and says so when the approval is gone because it was taken back.
    func readAfterWithdrawal(_ id: UUID) async {
        if withdrawal.isSaved {
            notice = .withdrawn(ApprovalItem.ID(kind: .leave, id: id))
        }
        await reload()
    }

    func hold(_ item: ApprovalItem) {
        held[item.id] = item
        notice = nil
    }

    /// The question is saved. A leave request now waits for the employee; a correction stays decidable.
    func asked(_ id: ApprovalItem.ID) async {
        guard asks[id] != nil else { return }
        asks[id] = nil
        held[id] = nil
        notice = .asked(id)
        if id.kind == .leave, let rows = load.value {
            load.replace(rows.compactMap { waiting($0, id) })
        }
        await reload()
    }

    func askFailed(_ id: ApprovalItem.ID, _ problem: APIProblem) async {
        guard asks[id] != nil else { return }
        tell(problem)
        guard [.notFound, .conflict, .denied].contains(problem.kind) else { return }
        await reload()
        let stillOpen = load.value?.first { $0.id == id }?.canDecide == true
        if [.notFound, .conflict].contains(problem.kind), load.problem == nil, !stillOpen {
            asks[id] = nil
            held[id] = nil
            notice = .gone(id, problem.message)
        }
    }

    private func waiting(_ item: ApprovalItem, _ id: ApprovalItem.ID) -> ApprovalItem? {
        guard item.id == id else { return item }
        guard source == .teamLeave, case var .leave(request) = item else { return nil }
        request.status = .moreInfo
        request.canDecide = false
        return status == nil || status == request.status ? .leave(request) : nil
    }

    private func makeWrite(_ id: ApprovalItem.ID) -> Write {
        Write { [weak self, api, scope] draft, key in
            let result = switch id.kind {
            case .leave:
                await api.decideLeave(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
            case .attendance:
                await api.decideCorrection(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
            case .details:
                await api.decideDetails(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
            case .service:
                await api.decideService(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
            }
            // Handled here so that a first send and a later status check behave the same.
            await self?.settle(id, draft.verdict, result)
            return result
        }
    }

    private func settle(
        _ id: ApprovalItem.ID, _ verdict: ApprovalVerdict, _ result: Result<DecisionReceipt, APIProblem>
    ) async {
        guard writes[id] != nil else { return }
        switch result {
        case let .success(receipt):
            await apply(receipt.verdict, periods: receipt.payrollRevisionPeriods, to: id)
        case let .failure(problem) where problem.kind == .savedEarlier:
            // The server matched the key to this same verdict. The paid months are not known here.
            await apply(verdict, periods: [], to: id)
        case let .failure(problem):
            tell(problem)
            guard [.notFound, .conflict, .denied, .outcomeUnknown, .keyReused].contains(problem.kind) else { return }
            await reload()
            let stillOpen = load.value?.first { $0.id == id }?.canDecide == true
            if [.notFound, .conflict].contains(problem.kind), load.problem == nil, !stillOpen {
                writes[id] = nil
                held[id] = nil
                notice = .gone(id, problem.message)
            }
        }
    }

    private func apply(_ verdict: ApprovalVerdict, periods: [String], to id: ApprovalItem.ID) async {
        writes[id] = nil
        held[id] = nil
        notice = .decided(id, verdict)
        payrollMonths = Set(payrollMonths).union(periods).sorted()
        if let rows = load.value {
            load.replace(rows.compactMap { updated($0, id, verdict) })
        }
        await reload()
    }

    /// The row after its confirmed decision: gone from the inbox, restated in team leave.
    private func updated(_ item: ApprovalItem, _ id: ApprovalItem.ID, _ verdict: ApprovalVerdict) -> ApprovalItem? {
        guard item.id == id else { return item }
        guard source == .teamLeave, case var .leave(request) = item else { return nil }
        request.status = verdict == .approve ? .approved : .rejected
        request.canDecide = false
        return status == nil || status == request.status ? .leave(request) : nil
    }

    private func forget() {
        writes.values.forEach { $0.retire() }
        writes = [:]
        withdrawal.retire()
        asks.values.forEach { $0.retire() }
        asks = [:]
        held = [:]
        payrollMonths = []
        notice = nil
    }

    private func tell(_ problem: APIProblem) {
        if [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            report(problem)
        }
    }
}
