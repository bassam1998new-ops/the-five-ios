import CoreNetwork
import Foundation
import Observation

/// Other people's requests for access, with one safe decision for each.
@MainActor
@Observable
final class AccessWaitingModel {
    typealias Write = SafeWrite<AccessDecision, Bool>

    enum Notice: Equatable {
        case approved
        case declined
    }

    let context: HRFeatureContext
    private(set) var waiting = LiveLoad<[WaitingAccessRequest]>()
    private(set) var writes: [UUID: Write] = [:]
    private(set) var notice: Notice?

    init(context: HRFeatureContext) {
        self.context = context
        context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        waiting = LiveLoad()
        writes.values.forEach { $0.retire() }
        writes = [:]
        notice = nil
    }

    func load() async {
        guard context.isCurrent() else { return }
        await context.reportManagementProblem(
            waiting.load { await context.managementAPI.waitingAccessRequests(context.scope) }
        )
    }

    /// A conflict means the server will not take this decision from the phone.
    func isClosedHere(_ request: WaitingAccessRequest) -> Bool {
        if case let .refused(problem) = writes[request.id]?.phase, problem.kind == .conflict {
            return true
        }
        return !context.isCurrent() || waiting.problem != nil || waiting.isLoading
            || !request.canDecideHere || waiting.value?.contains(request) != true
    }

    func decide(_ id: UUID, approve: Bool) async {
        guard context.isCurrent(), let request = waiting.value?.first(where: { $0.id == id }),
              !isClosedHere(request) else { return }
        let write = writes[id] ?? newWrite(request)
        let draft = write.unconfirmedDraft ?? AccessDecision(id: id, approve: approve)
        guard draft.id == request.id else { return }
        writes[id] = write
        notice = nil
        await write.send(draft)
        if write.isSaved {
            await saved(id)
        } else if case let .refused(problem) = write.phase {
            // A refusal of one row is not a sign that this person's own access changed.
            if context.isCurrent(), [.signedOut, .updateRequired].contains(problem.kind) {
                context.report(problem)
            }
            if problem.kind == .conflict {
                await load()
            }
        }
    }

    /// The server confirmed the decision, now or when an unconfirmed one was checked.
    func saved(_ id: UUID) async {
        guard context.isCurrent() else { return }
        if case let .confirmed(approved) = writes[id]?.phase {
            notice = approved ? .approved : .declined
        }
        writes[id] = nil
        await load()
    }

    private func newWrite(_ request: WaitingAccessRequest) -> Write {
        let context = context
        return SafeWrite { [weak self] decision, key in
            guard let self, context.isCurrent(), decision.id == request.id,
                  waiting.problem == nil, !waiting.isLoading,
                  waiting.value?.contains(request) == true, request.canDecideHere
            else { return .failure(APIProblem(.denied)) }
            return await context.managementAPI.decideAccessRequest(context.scope, key: key, decision)
        }
    }
}
