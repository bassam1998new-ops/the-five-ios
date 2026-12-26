import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// Answers are separate from approve/reject. A detail read is required before showing a composer;
/// a changed question must be reviewed again, and an ambiguous answer can only reuse the same key.
@MainActor
@Observable
final class PayslipQuestionModel {
    let id: UUID
    private(set) var detail = LiveLoad<PayslipQuestionDetail>()
    let write: SafeWrite<PayslipQuestionAnswer, UUID>
    private(set) var isReviewing = false
    private(set) var isStale = false
    private(set) var confirmedAction: PayslipQuestionAnswer.Action?
    private(set) var isRetired = false
    private(set) var retirementProblem = APIProblem(.signedOut)
    var queueRow: PayslipQuestionSummary?
    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void
    @ObservationIgnored var changed: @MainActor () async -> Void

    init(
        id: UUID, api: LiveAPI, scope: SessionScope, report: @escaping @MainActor (APIProblem) -> Void,
        changed: @escaping @MainActor () async -> Void = {}
    ) {
        self.id = id
        self.api = api
        self.scope = scope
        self.report = report
        self.changed = changed
        write = SafeWrite { answer, key in
            await api.answerPayslipQuestion(scope, key: key, id: id, answer: answer)
        }
    }

    var canCompose: Bool {
        !isRetired && !isReviewing && !detail.isLoading && detail.problem == nil
            && detail.value?.canReply == true && !write.isSending && write.unconfirmedDraft == nil
    }

    var waitingRow: ApprovalItem? {
        guard write.unconfirmedDraft != nil, !isRetired else { return nil }
        return queueRow.map(ApprovalItem.payslipQuestion)
    }

    func load() async {
        guard !isRetired else { return }
        // Do not display a prior salary/thread while permission for the exact row is being checked.
        let target = detail
        let problem = await target.load(fresh: true) { [api, scope, id] in
            await api.payslipQuestion(scope, id: id)
        }
        guard target === detail, !isRetired else { return }
        if let problem {
            handle(problem)
        } else if let value = detail.value, let first = value.thread.messages.first {
            // A notification may create the action before the inbox has ever loaded. Keep its
            // verified row for a possible unanswered receipt, not a guessed notice title.
            queueRow = PayslipQuestionSummary(
                id: id, employeeName: value.employeeName, period: value.period, category: value.thread.category,
                askedAt: first.sentAt, canReply: value.canReply
            )
        }
    }

    func submit(_ answer: PayslipQuestionAnswer, reviewed: PayslipQuestionDetail) async {
        guard !isRetired, reviewed.thread.requestID == id else { return }
        guard detail.value == reviewed else {
            isStale = detail.value != nil
            return
        }
        guard canCompose else { return }
        confirmedAction = nil
        isStale = false
        isReviewing = true
        // The server has no revision field for a question. Compare the complete reviewed value before
        // the initial write; a final concurrent resolve is still refused atomically on the server.
        await load()
        isReviewing = false
        guard !isRetired, detail.problem == nil, detail.value == reviewed, detail.value?.canReply == true else {
            isStale = !isRetired && detail.value != nil
            return
        }
        write.clear()
        await write.send(answer)
        await settle(answer.action)
    }

    func retry() async {
        guard !isRetired, !isReviewing, let draft = write.unconfirmedDraft else { return }
        isReviewing = true
        // A preflight state may have changed precisely because this write was saved. Only re-send
        // the same idempotency key and exact body to learn its outcome.
        // A fresh, exact read prevents a stale local grant from exposing a prior receipt.
        // A closed question can be the result of this operation, so closure alone does not block replay.
        await load()
        isReviewing = false
        guard !isRetired, detail.problem == nil, let current = detail.value,
              current.canReply || current.thread.status != .pending
        else { return }
        await write.retry()
        await settle(draft.action)
    }

    func retire() {
        isRetired = true
        detail = LiveLoad<PayslipQuestionDetail>()
        write.retire()
        isReviewing = false
        queueRow = nil
        confirmedAction = nil
        isStale = false
    }

    private func settle(_ action: PayslipQuestionAnswer.Action) async {
        guard !isRetired else { return }
        if write.isSaved {
            await load()
            guard !isRetired else { return }
            confirmedAction = action
            await changed()
        } else if let problem = write.problem {
            handle(problem)
            if problem.kind == .conflict || problem.kind == .keyReused {
                isStale = true
                await load()
                await changed()
            }
        }
    }

    private func handle(_ problem: APIProblem) {
        if [.denied, .signedOut, .notFound, .updateRequired, .notAvailable].contains(problem.kind) {
            retirementProblem = problem
            retire()
        }
        if problem.affectsAccount {
            report(problem)
        }
    }
}
