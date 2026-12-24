import CoreNetwork
import Foundation
import Observation

/// The list of past chats and the one that is open.
@MainActor
@Observable
final class DinaModel {
    let context: HRFeatureContext
    let chat: DinaChatModel
    private(set) var conversations = LiveLoad<[DinaConversation]>()
    private(set) var removal: SafeWrite<UUID, UUID>
    private(set) var deletedOne = false

    init(context: HRFeatureContext, ask: DinaChatModel.Ask? = nil) {
        self.context = context
        chat = DinaChatModel(context: context, ask: ask)
        removal = SafeWrite { _, _ in .failure(APIProblem(.unreachable)) }
        removal = makeRemoval()
        chat.accessLost = { [weak self] in self?.forget() }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    func title(_ conversation: DinaConversation) -> String {
        let title = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? copy("chat.untitled") : title
    }

    func load() async {
        let problem = await conversations.load { [context] in await context.api.dinaConversations(context.scope) }
        if let problem {
            note(problem)
        } else {
            await chat.loadLimits()
        }
    }

    func delete(_ id: UUID) async {
        deletedOne = false
        removal.clear()
        await removal.send(id)
    }

    private func makeRemoval() -> SafeWrite<UUID, UUID> {
        SafeWrite { [weak self, context] id, key in
            let result = await context.api.deleteDinaConversation(context.scope, key: key, id: id)
            // Handled here so that a first send and a later status check behave the same.
            await self?.settle(id, result)
            return result
        }
    }

    private func settle(_ id: UUID, _ result: Result<UUID, APIProblem>) async {
        switch result {
        case .success:
            deletedOne = true
            if chat.conversationID == id {
                await chat.startNew()
            }
            await load()
        case let .failure(problem):
            note(problem)
            if problem.kind == .notFound {
                await load()
            }
        }
    }

    private func forget() {
        removal.retire()
        conversations = LiveLoad()
        deletedOne = false
    }

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        if problem.kind != .updateRequired {
            chat.forget()
            forget()
        }
        context.report(problem)
    }
}
