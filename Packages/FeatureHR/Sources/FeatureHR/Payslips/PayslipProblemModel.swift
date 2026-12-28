import CoreNetwork
import Foundation
import Observation

/// "Something is wrong with this payslip": what was already sent about one payslip, and the next message.
@MainActor
@Observable
final class PayslipProblemModel {
    let context: HRFeatureContext
    let payslipID: UUID
    private(set) var problem = LiveLoad<PayslipProblem>()
    let write: SafeWrite<PayslipProblemDraft, UUID>
    var isWriting = false
    var category = PayslipProblem.Category.salary
    var message = ""
    @ObservationIgnored private let current: @MainActor @Sendable () -> Bool

    init(context: HRFeatureContext, payslipID: UUID, current: @escaping @MainActor @Sendable () -> Bool) {
        self.context = context
        self.payslipID = payslipID
        self.current = current
        let api = context.ownAPI(.payslips, requiring: [.payslips], whileAdmitted: current)
        write = SafeWrite { draft, key in
            await api.sendPayslipProblem(context.scope, key: key, id: payslipID, draft: draft)
        }
        _ = context.onRetirement { [weak self] in
            self?.write.retire()
            self?.problem = LiveLoad()
            self?.message = ""
            self?.isWriting = false
        }
    }

    /// Nil until there is a message of a length the server takes.
    var draft: PayslipProblemDraft? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard current(), context.admitsOwn(.payslips, requiring: [.payslips]), !text.isEmpty,
              text.utf16.count <= PayslipProblemDraft.limit else { return nil }
        return PayslipProblemDraft(category: category, message: text)
    }

    func load() async {
        guard current(), context.admitsOwn(.payslips, requiring: [.payslips]) else { return }
        let load = problem
        let api = context.ownAPI(.payslips, requiring: [.payslips], whileAdmitted: current)
        let failure = await load.load { await api.payslipProblem(context.scope, id: payslipID) }
        if context.isCurrent(), problem === load { context.noteEmployeeProblem(failure) }
    }

    /// Opening the form never drops a message that is still waiting to be checked.
    func compose() {
        guard current(), context.admitsOwn(.payslips, requiring: [.payslips]) else { return }
        if write.unconfirmedDraft == nil {
            write.clear()
            category = problem.value?.category ?? .salary
            message = ""
        }
        isWriting = true
    }

    func send() async {
        guard let draft else { return }
        await write.send(draft)
        if write.isSaved {
            await sent()
        } else if let refusal = write.problem {
            context.noteEmployeeProblem(refusal)
            if [.conflict, .notFound].contains(refusal.kind) {
                await load()
            }
        }
    }

    /// After the server confirmed the message, by the first send or by a later check.
    func sent() async {
        isWriting = false
        await load()
    }
}
