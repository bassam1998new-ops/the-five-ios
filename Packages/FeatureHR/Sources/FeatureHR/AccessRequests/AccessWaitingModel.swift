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
    let waiting = LiveLoad<[WaitingAccessRequest]>()
    private(set) var writes: [UUID: Write] = [:]
    private(set) var notice: Notice?

    init(context: HRFeatureContext) {
        self.context = context
    }

    func load() async {
        await context.noteEmployeeProblem(
            waiting.load { await context.api.waitingAccessRequests(context.scope) }
        )
    }

    /// A conflict means the server will not take this decision from the phone.
    func isClosedHere(_ request: WaitingAccessRequest) -> Bool {
        if case let .refused(problem) = writes[request.id]?.phase, problem.kind == .conflict {
            return true
        }
        return !request.canDecideHere
    }

    func decide(_ id: UUID, approve: Bool) async {
        let write = writes[id] ?? newWrite()
        writes[id] = write
        notice = nil
        await write.send(write.unconfirmedDraft ?? AccessDecision(id: id, approve: approve))
        if write.isSaved {
            await saved(id)
        } else if case let .refused(problem) = write.phase {
            // A refusal of one row is not a sign that this person's own access changed.
            if [.signedOut, .updateRequired].contains(problem.kind) {
                context.report(problem)
            }
            if problem.kind == .conflict {
                await load()
            }
        }
    }

    /// The server confirmed the decision, now or when an unconfirmed one was checked.
    func saved(_ id: UUID) async {
        if case let .confirmed(approved) = writes[id]?.phase {
            notice = approved ? .approved : .declined
        }
        writes[id] = nil
        await load()
    }

    private func newWrite() -> Write {
        let api = context.api
        let scope = context.scope
        return SafeWrite { decision, key in
            await api.decideAccessRequest(scope, key: key, decision)
        }
    }
}
