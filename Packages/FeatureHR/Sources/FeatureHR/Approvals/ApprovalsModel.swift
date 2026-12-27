import CoreAuth
import CoreContracts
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
    private(set) var load = LiveLoad<[ApprovalItem]>()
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
    @ObservationIgnored private lazy var withdrawalWrite = makeWithdrawal()
    var withdrawal: SafeWrite<LeaveUndo, UUID> { withdrawalWrite }
    let intents: ApprovalIntentStore

    /// The server offers the photos and videos sent for a correction.
    @ObservationIgnored let opensProof: Bool
    let opensPayslipQuestions: Bool
    private let questionStore: PayslipQuestionStore
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored let report: @MainActor (APIProblem) -> Void
    @ObservationIgnored let isCurrent: @MainActor () -> Bool
    @ObservationIgnored private let questionAPI: LiveAPI
    @ObservationIgnored private let questionReport: @MainActor (APIProblem) -> Void
    @ObservationIgnored var proofModels: [UUID: ProofReviewModel] = [:]

    init(
        source: Source, api: LiveAPI, scope: SessionScope, opensProof: Bool = false,
        opensPayslipQuestions: Bool = false, questionStore: PayslipQuestionStore? = nil,
        report: @escaping @MainActor (APIProblem) -> Void,
        isCurrent: @escaping @MainActor () -> Bool = { true },
        questionAPI: LiveAPI? = nil, questionReport: (@MainActor (APIProblem) -> Void)? = nil,
        intents: ApprovalIntentStore? = nil
    ) {
        self.opensProof = opensProof
        self.opensPayslipQuestions = opensPayslipQuestions
        self.questionStore = questionStore ?? PayslipQuestionStore(
            scope: scope,
            authorityRevision: 0,
            space: .management
        )
        self.source = source
        self.api = api
        self.scope = scope
        self.report = report
        self.isCurrent = isCurrent
        self.questionAPI = questionAPI ?? api
        self.questionReport = questionReport ?? report
        self.intents = intents ?? ApprovalIntentStore(scope: scope, authorityRevision: 0, space: .management)
        requestProof = RemoteFilePreview(api: api, scope: scope, report: report)
    }

    convenience init(source: Source, context: HRFeatureContext) {
        self.init(
            source: source, api: context.managementAPI, scope: context.scope,
            opensProof: context.has(.correctionProof),
            opensPayslipQuestions: source == .inbox && context.has(.payroll)
                && context.can(.management(.requests)) && context.can(.management(.payrollOverview)),
            questionStore: context.payslipQuestionStore, report: { context.reportManagementProblem($0) },
            isCurrent: {
                context.isCurrent() && (context.approvalIntentStore?.matches(
                    scope: context.scope, authorityRevision: context.authorityRevision, space: context.space
                ) ?? true)
            },
            questionAPI: context.api, questionReport: context.report, intents: context.approvalIntentStore
        )
        context.onRetirement { [weak self] in self?.retire() }
    }

    static func noteLimit(_ kind: ApprovalItem.Kind) -> Int {
        switch kind {
        case .leave, .service: 1000
        case .attendance: 500
        case .details, .payslipQuestion: 300
        }
    }

    var unconfirmed: [ApprovalItem] {
        guard isCurrent() else { return [] }
        let waiting = held.values
            .filter { writes[$0.id]?.unconfirmedDraft != nil || asks[$0.id]?.unconfirmedDraft != nil }
        let questions = opensPayslipQuestions ? questionStore.activeModels.compactMap(\.waitingRow) : []
        return (waiting + questions).sorted { $0.createdAt > $1.createdAt }
    }

    /// The rows under the filters, newest first, without the ones waiting to be checked.
    var rows: [ApprovalItem] {
        guard isCurrent() else { return [] }
        let waiting = Set(unconfirmed.map(\.id))
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (load.value ?? []).filter { item in
            !waiting.contains(item.id) && (kind == nil || item.id.kind == kind)
                && (text.isEmpty || item.number.localizedCaseInsensitiveContains(text)
                    || item.personName?.localizedStandardContains(text) == true)
        }
    }

    func count(_ kind: ApprovalItem.Kind?) -> Int {
        isCurrent() ? (load.value ?? []).filter { kind == nil || $0.id.kind == kind }.count : 0
    }

    func item(_ id: ApprovalItem.ID) -> ApprovalItem? {
        guard isCurrent() else { return nil }
        return load.value?.first { $0.id == id }
    }

    /// A new action can never start from an unconfirmed or stale held row.
    func currentItem(_ id: ApprovalItem.ID) -> ApprovalItem? {
        guard isCurrent(), !load.isLoading, load.problem == nil else { return nil }
        return load.value?.first { $0.id == id }
    }

    func reload(fresh: Bool = false) async {
        guard isCurrent() else { return }
        // The next authorized read may change the same row's proof, not merely remove its ID.
        requestProof.invalidateScoped()
        let source = source
        let status = status
        let opensPayslipQuestions = opensPayslipQuestions
        let problem = await load.load(fresh: fresh) { [api, scope] in
            switch source {
            case .inbox: await api.approvalInbox(scope, includePayslipQuestions: opensPayslipQuestions)
            case .teamLeave: await api.teamLeave(scope, status: status)
            }
        }
        guard isCurrent() else { return }
        retireMissingProofs()
        guard let problem else {
            // A row absent after refresh might be closed, or no longer visible to this person.
            // Check the exact question before keeping a previously unconfirmed row in the queue.
            let listed = Set((load.value ?? []).filter { $0.id.kind == .payslipQuestion }.map(\.id.id))
            for question in questionStore.activeModels {
                guard opensPayslipQuestions, question.write.unconfirmedDraft != nil,
                      !listed.contains(question.id) else { continue }
                await question.load()
            }
            return
        }
        tell(problem)
        if problem.kind == .denied || problem.kind == .signedOut {
            forget()
        }
    }

    /// Both a refreshed queue and the question page keep the same action while it is being checked.
    func questionModel(_ id: UUID) -> PayslipQuestionModel {
        let model = questionStore.model(id: id, api: questionAPI, scope: scope, report: questionReport)
        model.changed = { [weak self] in await self?.reload() }
        if !model.isRetired, case let .payslipQuestion(row) = item(ApprovalItem.ID(kind: .payslipQuestion, id: id)) {
            model.queueRow = row
        }
        return model
    }

    /// Does nothing when the person may not decide this row or a decision on it is already open.
    func decide(_ id: ApprovalItem.ID, _ verdict: ApprovalVerdict, note: String = "") async {
        guard id.kind != .payslipQuestion, !intents.isOpen(id), let item = currentItem(id), item.canDecide,
              verdict == .reject || !item.needsWitness,
              asks[id]?.isSending != true, asks[id]?.unconfirmedDraft == nil
        else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf16.count <= Self.noteLimit(id.kind), verdict == .approve || !text.isEmpty else { return }
        let write = writes[id] ?? makeWrite(id, row: item)
        guard !write.isSending, write.unconfirmedDraft == nil else { return }
        writes[id] = write
        held[id] = item
        notice = nil
        sent[id] = verdict
        await write.send(DecisionDraft(verdict: verdict, note: text.isEmpty ? nil : text))
    }

    func withdraw(_ id: UUID, note: String) async {
        guard isCurrent(), withdrawal.isOpen(to: id) else { return }
        if withdrawal.unconfirmedDraft?.id == id {
            await withdrawal.retry()
            if withdrawal.isSaved { await readAfterWithdrawal(id) }
            return
        }
        guard case let .leave(request) = currentItem(.init(kind: .leave, id: id)),
              request.canUndo, !intents.isOpen(.init(kind: .leave, id: id)) else { return }
        await withdrawal.withdraw(id, note: note, report: tell) { await readAfterWithdrawal(id) }
    }

    /// Reads the list again, and says so when the approval is gone because it was taken back.
    func readAfterWithdrawal(_ id: UUID) async {
        guard isCurrent() else { return }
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
        guard isCurrent(), asks[id] != nil else { return }
        asks[id] = nil
        held[id] = nil
        notice = .asked(id)
        if id.kind == .leave, let rows = load.value {
            load.replace(rows.compactMap { waiting($0, id) })
        }
        await reload()
    }

    func askFailed(_ id: ApprovalItem.ID, _ problem: APIProblem) async {
        guard isCurrent(), asks[id] != nil else { return }
        tell(problem)
        guard [.notFound, .conflict, .denied].contains(problem.kind) else { return }
        await reload()
        guard isCurrent() else { return }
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

    private func makeWrite(_ id: ApprovalItem.ID, row original: ApprovalItem?) -> Write {
        Write { [weak self] draft, key in
            guard let self, isCurrent() else { return .failure(APIProblem(.denied)) }
            let canStart = original.map { $0.canDecide && currentItem(id) == $0 } ?? false
            guard canStart || self.canRecoverOriginal(id) else { return .failure(APIProblem(.denied)) }
            let result = await intents.run(id, intent: .decision(draft), proposedKey: key, canStart: canStart) {
                originalKey, _ in
                await self.sendDecision(id, draft, key: originalKey)
            }
            await self.settle(id, draft.verdict, result)
            return result
        }
    }

    private func sendDecision(
        _ id: ApprovalItem.ID, _ draft: DecisionDraft, key: UUID
    ) async -> Result<DecisionReceipt, APIProblem> {
        switch id.kind {
        case .leave:
            await api.decideLeave(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
        case .attendance:
            await api.decideCorrection(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
        case .details:
            await api.decideDetails(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
        case .service:
            await api.decideService(scope, key: key, id: id.id, verdict: draft.verdict, note: draft.note)
        case .payslipQuestion:
            .failure(APIProblem(.invalid))
        }
    }

    private func makeWithdrawal() -> SafeWrite<LeaveUndo, UUID> {
        SafeWrite { [weak self] undo, key in
            guard let self, isCurrent() else { return .failure(APIProblem(.denied)) }
            let id = ApprovalItem.ID(kind: .leave, id: undo.id)
            let canStart: Bool = if case let .leave(request) = currentItem(id) { request.canUndo } else { false }
            guard canStart || canRecoverOriginal(id) else { return .failure(APIProblem(.denied)) }
            return await intents.run(id, intent: .withdrawal(undo), proposedKey: key, canStart: canStart) {
                originalKey, _ in
                await self.api.undoLeaveApproval(self.scope, key: originalKey, undo)
            }
        }
    }

    func canRecoverOriginal(_ id: ApprovalItem.ID) -> Bool {
        guard isCurrent(), !load.isLoading, load.problem == nil, load.value != nil,
              intents.intent(id) != nil, source == .inbox || id.kind == .leave else { return false }
        // A still-visible pending row explicitly refused for this caller does not re-admit a write.
        // An absent or terminal row may be the exact already-committed original, checked by its key.
        if let item = currentItem(id) {
            switch item {
            case let .leave(request) where request.status == .pending && !request.canDecide: return false
            case let .details(request) where request.status == .pending && !request.canDecide: return false
            case let .service(request) where request.status == .pending && !request.canDecide: return false
            default: break
            }
        }
        return true
    }

    /// A pending action can be checked from the other already-admitted entry without a second row
    /// cache or a new key. This is only the exact original action, never a new decision.
    var recoverable: [ApprovalItem.ID] {
        guard isCurrent(), !load.isLoading, load.problem == nil, load.value != nil else { return [] }
        return intents.uncertainIDs.filter { id in
            guard canRecoverOriginal(id) else { return false }
            if case .withdrawal = intents.intent(id), source != .teamLeave { return false }
            return currentItem(id) == nil || held[id] == nil
                || (writes[id]?.unconfirmedDraft == nil && asks[id]?.unconfirmedDraft == nil
                    && withdrawal.unconfirmedDraft?.id != id.id)
        }
    }

    func recover(_ id: ApprovalItem.ID) async {
        guard recoverable.contains(id), let intent = intents.intent(id) else { return }
        switch intent {
        case let .decision(draft):
            let write = makeWrite(id, row: nil)
            writes[id] = write
            sent[id] = draft.verdict
            await write.send(draft)
        case let .question(draft):
            let write = makeAsk(id, row: nil)
            asks[id] = write
            await write.send(draft)
            if write.isSaved { await asked(id) }
        case let .withdrawal(undo):
            guard source == .teamLeave, withdrawal.isOpen(to: undo.id) else { return }
            await withdrawal.send(undo)
            if withdrawal.isSaved { await readAfterWithdrawal(undo.id) }
        }
    }

    private func settle(
        _ id: ApprovalItem.ID, _ verdict: ApprovalVerdict, _ result: Result<DecisionReceipt, APIProblem>
    ) async {
        guard isCurrent(), writes[id] != nil else { return }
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
            guard isCurrent() else { return }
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

    private func retire() {
        load = LiveLoad()
        forget(retireQuestions: false)
    }

    private func forget(retireQuestions: Bool = true) {
        proofModels.values.forEach { $0.retire() }
        proofModels = [:]
        requestProof.invalidateScoped()
        writes.values.forEach { $0.retire() }
        writes = [:]
        withdrawal.retire()
        asks.values.forEach { $0.retire() }
        asks = [:]
        held = [:]
        if retireQuestions, opensPayslipQuestions {
            questionStore.retire()
        }
        payrollMonths = []
        notice = nil
    }

    private func tell(_ problem: APIProblem) {
        if isCurrent(), [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            report(problem)
        }
    }
}
