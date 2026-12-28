import CoreNetwork
import Foundation
import Observation

/// One support case: what was said on it, and the person's next reply.
@MainActor
@Observable
final class SupportThreadModel {
    let context: HRFeatureContext
    let ticket: SupportTicket
    let thread = LiveLoad<SupportThread>()
    let write: SafeWrite<String, UUID>
    var text = ""
    /// The list shows the case's state, which a reply can change.
    @ObservationIgnored private let changed: @MainActor () async -> Void

    init(context: HRFeatureContext, ticket: SupportTicket, changed: @escaping @MainActor () async -> Void) {
        self.context = context
        self.ticket = ticket
        self.changed = changed
        write = SafeWrite { text, key in
            await context.api.replyToSupport(context.scope, key: key, id: ticket.id, text: text)
        }
    }

    var reply: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func load() async {
        await context.noteEmployeeProblem(
            thread.load { [context, ticket] in await context.api.supportThread(context.scope, id: ticket.id) }
        )
    }

    func send() async {
        guard !reply.isEmpty else { return }
        await write.send(reply)
        if write.isSaved {
            await sent()
        } else if let problem = write.problem {
            context.noteEmployeeProblem(problem)
        }
    }

    /// After the server confirmed the reply, by the first send or by a later check.
    func sent() async {
        text = ""
        await load()
        await changed()
    }
}
