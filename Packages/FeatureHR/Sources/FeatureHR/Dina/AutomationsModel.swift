import CoreNetwork
import Foundation
import Observation

/// The exact returned definition seen in review. The server has no client supplied version fence.
struct AutomationPause: Equatable, Sendable, Identifiable {
    let row: DinaAutomation
    var id: UUID { row.id }
    var name: String { row.name }
}

@MainActor
@Observable
final class AutomationsModel {
    let context: HRFeatureContext
    let automations = LiveLoad<DinaAutomations>()
    private(set) var pending: AutomationPause?
    private(set) var busy = false
    private(set) var done: String?
    private(set) var problem: APIProblem?
    private(set) var isRetired = false
    @ObservationIgnored private var pendingKey: UUID?

    init(context: HRFeatureContext) {
        self.context = context
        context.onRetirement { [weak self] in self?.retire() }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    private var admitted: Bool {
        !isRetired && context.has(.dina)
    }

    private var api: LiveAPI {
        context.api.dinaAdmitted { [weak self] in self?.admitted == true }
    }

    func canPause(_ automation: DinaAutomation) -> Bool {
        admitted && !automations.isLoading && automations.problem == nil && !busy && pending == nil
            && automation.canPause && automation.state == .active && automations.value?.canManage == true
            && automations.value?.items.contains(automation) == true
    }

    func load() async {
        guard admitted else { return }
        let api = api
        if let problem = await automations.load({ [context] in await api.dinaAutomations(context.scope) }) {
            guard admitted, !Task.isCancelled else { return }
            note(problem)
        }
    }

    func pause(_ confirmed: AutomationPause) async {
        guard canPause(confirmed.row) else { return }
        done = nil
        problem = nil
        let key = UUID()
        await attempt(confirmed, key: key, recovering: false)
    }

    /// Recheck exact current state; only an unchanged, still positively admitted active row may
    /// replay the original keyed pause. An observed paused row does not prove which action paused it.
    func check() async {
        guard admitted, !busy, let pending, let key = pendingKey else { return }
        await attempt(pending, key: key, recovering: true)
    }

    private func attempt(_ reviewed: AutomationPause, key: UUID, recovering: Bool) async {
        busy = true
        problem = nil
        defer { busy = false }
        let fresh = await api.dinaAutomations(context.scope)
        guard admitted, !Task.isCancelled else { return }
        switch fresh {
        case let .success(value):
            automations.replace(value)
            guard let row = value.items.first(where: { $0.id == reviewed.id }) else {
                pending = nil
                pendingKey = nil
                done = copy("automations.missing")
                return
            }
            if recovering, row.state == .paused {
                pending = nil
                pendingKey = nil
                done = copy("automations.observedPaused")
                return
            }
            guard value.canManage, row == reviewed.row, row.canPause, row.state == .active else {
                pending = nil
                pendingKey = nil
                done = copy("automations.changed")
                return
            }
        case let .failure(refusal):
            problem = refusal
            note(refusal)
            return
        }

        let response = await api.pauseDinaAutomation(context.scope, key: key, id: reviewed.id)
        guard admitted, !Task.isCancelled else { return }
        await settle(response, reviewed: reviewed, key: key)
    }

    private func settle(
        _ response: Result<UUID, APIProblem>, reviewed: AutomationPause, key: UUID
    ) async {
        switch response {
        case .success:
            await load()
            guard admitted, !Task.isCancelled else { return }
            pending = nil
            pendingKey = nil
            let readBack = automations.problem == nil
                && automations.value?.items.contains { $0.id == reviewed.id && $0.state == .paused } == true
            done = readBack ? copy.filled("automations.pause.done", reviewed.name) : copy("automations.pause.refresh")
        case let .failure(refusal):
            if refusal.leavesWriteUnconfirmed || refusal.kind == .savedEarlier {
                pending = reviewed
                pendingKey = key
                problem = refusal
            } else {
                pending = nil
                pendingKey = nil
                problem = refusal
                note(refusal)
                await load()
            }
        }
    }

    private func retire(_ reason: APIProblem = APIProblem(.signedOut)) {
        guard !isRetired else { return }
        isRetired = true
        busy = false
        automations.retire(reason)
        pending = nil
        pendingKey = nil
        done = nil
        problem = nil
    }

    private func note(_ refusal: APIProblem) {
        guard [.signedOut, .denied, .updateRequired, .notAvailable].contains(refusal.kind) else { return }
        retire(refusal)
        context.report(refusal)
    }
}
