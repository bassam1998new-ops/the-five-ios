import CoreNetwork
import Foundation
import Observation

/// Asking People HR to change one of the person's details.
@MainActor
@Observable
final class DetailsRequestModel {
    let context: HRFeatureContext
    let write: SafeWrite<DetailsChangeDraft, UUID>
    var field = DetailsField.phone
    var value = ""
    var reason = ""

    init(context: HRFeatureContext) {
        self.context = context
        let api = context.ownAPI(.requests)
        write = SafeWrite { draft, key in
            await api.sendDetails(context.scope, key: key, draft)
        }
        _ = context.onRetirement { [weak self] in
            self?.write.retire()
            self?.value = ""
            self?.reason = ""
        }
    }

    /// Nil until there is something to send. The server says what else is wrong.
    var draft: DetailsChangeDraft? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard context.admitsOwn(.requests), !value.isEmpty else { return nil }
        return DetailsChangeDraft(
            field: field, value: value, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// A clean form, unless a send is still waiting to be checked.
    func compose() {
        guard context.admitsOwn(.requests), write.unconfirmedDraft == nil, !write.isSending else { return }
        write.clear()
        field = .phone
        value = ""
        reason = ""
    }

    func send() async {
        guard let draft else { return }
        await write.send(draft)
        if let problem = write.problem {
            context.noteEmployeeProblem(problem)
        }
    }
}
