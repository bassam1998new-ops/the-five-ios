import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class DinaMemoryModel {
    static let limit = 2000

    let context: HRFeatureContext
    let memories = LiveLoad<[DinaMemory]>()
    private(set) var addition: SafeWrite<String, UUID>
    private(set) var removal: SafeWrite<UUID, UUID>
    private(set) var notice: String?
    var draft = ""

    init(context: HRFeatureContext) {
        self.context = context
        addition = SafeWrite { _, _ in .failure(APIProblem(.unreachable)) }
        removal = SafeWrite { _, _ in .failure(APIProblem(.unreachable)) }
        addition = SafeWrite { [weak self, context] text, key in
            let result = await context.api.addDinaMemory(context.scope, key: key, text: text)
            await self?.settle(result, done: "memory.added", clearsDraft: true)
            return result
        }
        removal = SafeWrite { [weak self, context] id, key in
            let result = await context.api.deleteDinaMemory(context.scope, key: key, id: id)
            await self?.settle(result, done: "memory.forgotten", clearsDraft: false)
            return result
        }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    var text: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canAdd: Bool {
        !text.isEmpty && text.utf16.count <= Self.limit && !addition.isSending && addition.unconfirmedDraft == nil
    }

    func load() async {
        if let problem = await memories.load({ [context] in await context.api.dinaMemories(context.scope) }) {
            note(problem)
        }
    }

    /// Called after the person confirmed that this should be remembered.
    func add() async {
        guard canAdd else { return }
        notice = nil
        addition.clear()
        await addition.send(text)
    }

    func forget(_ memory: DinaMemory) async {
        guard memory.owner == .personal, removal.unconfirmedDraft == nil else { return }
        notice = nil
        removal.clear()
        await removal.send(memory.id)
    }

    private func settle(_ result: Result<UUID, APIProblem>, done: String, clearsDraft: Bool) async {
        switch result {
        case .success:
            notice = copy(done)
            if clearsDraft {
                draft = ""
            }
            await load()
        case let .failure(problem):
            note(problem)
            if problem.kind == .notFound {
                await load()
            }
        }
    }

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        if problem.kind != .updateRequired {
            addition.retire()
            removal.retire()
            draft = ""
            notice = nil
        }
        context.report(problem)
    }
}
