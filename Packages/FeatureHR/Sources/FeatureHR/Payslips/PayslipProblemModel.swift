import CoreNetwork
import Foundation
import Observation

/// "Something is wrong with this payslip": what was already sent about one payslip, and the next message.
@MainActor
@Observable
final class PayslipProblemModel {
    let context: HRFeatureContext
    let payslipID: UUID
    let problem = LiveLoad<PayslipProblem>()
    let write: SafeWrite<PayslipProblemDraft, UUID>
    var isWriting = false
    var category = PayslipProblem.Category.salary
    var message = ""

    init(context: HRFeatureContext, payslipID: UUID) {
        self.context = context
        self.payslipID = payslipID
        write = SafeWrite { draft, key in
            await context.api.sendPayslipProblem(context.scope, key: key, id: payslipID, draft: draft)
        }
    }

    /// Nil until there is a message of a length the server takes.
    var draft: PayslipProblemDraft? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf16.count <= PayslipProblemDraft.limit else { return nil }
        return PayslipProblemDraft(category: category, message: text)
    }

    func load() async {
        await context.noteEmployeeProblem(
            problem.load { [context, payslipID] in await context.api.payslipProblem(context.scope, id: payslipID) }
        )
    }

    /// Opening the form never drops a message that is still waiting to be checked.
    func compose() {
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
