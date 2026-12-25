import CoreNetwork
import Foundation
import Observation

/// What the person confirmed, with the name they saw when they did.
struct AutomationPause: Equatable, Sendable, Identifiable {
    let id: UUID
    let name: String
}

@MainActor
@Observable
final class AutomationsModel {
    let context: HRFeatureContext
    let automations = LiveLoad<DinaAutomations>()
    private(set) var change: SafeWrite<AutomationPause, UUID>
    private(set) var done: String?

    init(context: HRFeatureContext) {
        self.context = context
        change = SafeWrite { _, _ in .failure(APIProblem(.unreachable)) }
        change = SafeWrite { [weak self, context] change, key in
            let result = await context.api.pauseDinaAutomation(context.scope, key: key, id: change.id)
            await self?.settle(change, result)
            return result
        }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    /// Only what the server offers, and nothing while a change is open.
    func canPause(_ automation: DinaAutomation) -> Bool {
        automation.canPause && !change.isSending && change.unconfirmedDraft == nil
    }

    func load() async {
        let problem = await automations.load { [context] in await context.api.dinaAutomations(context.scope) }
        if let problem {
            note(problem)
        }
    }

    func pause(_ confirmed: AutomationPause) async {
        done = nil
        change.clear()
        await change.send(confirmed)
    }

    private func settle(_ sent: AutomationPause, _ result: Result<UUID, APIProblem>) async {
        if case let .failure(problem) = result, problem.kind != .savedEarlier {
            note(problem)
            if [.notFound, .denied, .conflict].contains(problem.kind) {
                await load()
            }
            return
        }
        done = copy.filled("automations.pause.done", sent.name)
        await load()
    }

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        if problem.kind == .signedOut {
            change.retire()
            done = nil
        }
        context.report(problem)
    }
}
