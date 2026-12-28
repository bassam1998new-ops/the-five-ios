import CoreNetwork
import Foundation
import Observation

@MainActor
private final class SupportThreadFence {
    var active = true
    var verified = false
}

/// One support case: what was said on it, and the person's next reply.
@MainActor
@Observable
final class SupportThreadModel {
    let context: HRFeatureContext
    let ticketID: UUID
    let thread = LiveLoad<SupportThread>()
    let write: SafeWrite<String, UUID>
    @ObservationIgnored private let access: BusinessPageAccess
    @ObservationIgnored private let fence: SupportThreadFence
    private var retired = false
    var text = ""
    /// The list shows the case's state, which a reply can change.
    @ObservationIgnored private let changed: @MainActor () async -> Void

    init(context: HRFeatureContext, id: UUID, changed: @escaping @MainActor () async -> Void) {
        self.context = context
        ticketID = id
        self.changed = changed
        let fence = SupportThreadFence()
        self.fence = fence
        access = context.api.businessPageAccess(context.scope) {
            context.has(.support) && fence.active
        }
        let replyAccess = context.api.businessPageAccess(context.scope) {
            context.has(.support) && fence.active && fence.verified
        }
        write = SafeWrite { text, key in
            await replyAccess.replyToSupport(key: key, id: id, text: text)
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    var reply: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canReply: Bool {
        !retired && context.has(.support) && !thread.isLoading && thread.problem == nil
            && thread.value?.ticket.id == ticketID
    }

    func load() async {
        guard !retired, context.has(.support) else { return }
        fence.verified = false
        let problem = await thread.load(fresh: true) { await access.supportThread(id: ticketID) }
        guard !retired, context.has(.support), !Task.isCancelled else { return }
        context.noteBusinessProblem(problem)
        fence.verified = thread.problem == nil && thread.value?.ticket.id == ticketID
        if let problem, problem.endsBusinessRead {
            write.retire()
            text = ""
            thread.retire(problem)
        }
    }

    func send() async {
        guard canReply, !reply.isEmpty else { return }
        await write.send(reply)
        guard !retired, context.has(.support), !Task.isCancelled else { return }
        if write.isSaved {
            await sent()
        } else if let problem = write.problem {
            context.noteBusinessProblem(problem)
            if problem.endsBusinessRead {
                fence.verified = false
                write.retire()
                text = ""
                thread.retire(problem)
            }
        }
    }

    /// After the server confirmed the reply, by the first send or by a later check.
    func sent() async {
        guard !retired, context.has(.support), write.isSaved else { return }
        text = ""
        await load()
        guard !retired, context.has(.support) else { return }
        await changed()
    }

    func retire() {
        retired = true
        fence.active = false
        fence.verified = false
        thread.retire(APIProblem(.notAvailable))
        write.retire()
        text = ""
    }
}
