import CoreNetwork
import Foundation
import Observation

/// What the person confirmed, with the name they saw when they did.
struct AutomationChange: Equatable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let action: DinaAutomationAction
}

@MainActor
@Observable
final class AutomationsModel {
    let context: HRFeatureContext
    let automations = LiveLoad<DinaAutomations>()
    private(set) var change: SafeWrite<AutomationChange, DinaAutomationReceipt>
    private(set) var done: String?

    init(context: HRFeatureContext) {
        self.context = context
        change = SafeWrite { _, _ in .failure(APIProblem(.unreachable)) }
        change = SafeWrite { [weak self, context] change, key in
            let result = await context.api.actOnDinaAutomation(
                context.scope, key: key, id: change.id, action: change.action
            )
            await self?.settle(change, result)
            return result
        }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    /// Nothing is offered unless the server said this person may manage, or while a change is open.
    func actions(for automation: DinaAutomation) -> [DinaAutomationAction] {
        guard automations.value?.canManage == true, !change.isSending, change.unconfirmedDraft == nil else {
            return []
        }
        return switch automation.state {
        case .active: [.pause, .runNow]
        case .paused: [.resume]
        case .other: []
        }
    }

    func load() async {
        let problem = await automations.load { [context] in await context.api.dinaAutomations(context.scope) }
        if let problem {
            note(problem)
        }
    }

    func perform(_ confirmed: AutomationChange) async {
        done = nil
        change.clear()
        await change.send(confirmed)
    }

    private func settle(_ sent: AutomationChange, _ result: Result<DinaAutomationReceipt, APIProblem>) async {
        switch result {
        case let .success(receipt):
            done = copy.filled("automations.\(receipt.action.rawValue).done", sent.name)
            await load()
        case let .failure(problem):
            note(problem)
            if [.notFound, .denied, .conflict].contains(problem.kind) {
                await load()
            }
        }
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
