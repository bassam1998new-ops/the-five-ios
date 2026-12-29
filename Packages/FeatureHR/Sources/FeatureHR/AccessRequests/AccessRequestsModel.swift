import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// The person's own waiting requests, and asking for one more section.
@MainActor
@Observable
public final class AccessRequestsModel {
    /// Sections a member may ask for.
    nonisolated static let sections: [HRSection] = [
        .overview, .pipeline, .candidates, .roles, .imports, .payroll, .attendance, .people, .leaves,
        .documents, .assets, .projects, .finance, .reports, .calendar, .archive,
    ]

    public let context: HRFeatureContext
    public let pending = LiveLoad<[AccessRequestItem]>()
    public let write: SafeWrite<AccessAskDraft, AccessRequestReceipt>
    public var section: String?
    public var note = ""

    public init(context: HRFeatureContext) {
        self.context = context
        let api = context.api
        let scope = context.scope
        write = SafeWrite { draft, key in
            guard context.isCurrent() else { return .failure(APIProblem(.notAvailable)) }
            return await api.createAccessRequest(scope, key: key, draft) {
                context.isCurrent()
            }
        }
        context.onRetirement { [weak self] in
            self?.write.retire()
            self?.pending.retire()
            self?.section = nil
            self?.note = ""
        }
    }

    /// Nothing is drawn for someone the server does not answer.
    public var isHidden: Bool {
        pending.value == nil && [.denied, .notAvailable].contains(pending.problem?.kind)
    }

    public var choices: [String] {
        let waiting = Set((pending.value ?? []).map(\.section))
        guard context.isCurrent() else { return [] }
        return Self.sections.filter { !opensPage($0) && !waiting.contains($0.rawValue) }.map(\.rawValue)
    }

    private func opensPage(_ section: HRSection) -> Bool {
        context.destinations.contains {
            if case let .everyoneIn(sections) = $0.entry.need {
                return sections.contains(section)
            }
            return [.everyone(section), .beyondSelf([section])].contains($0.entry.need)
        }
    }

    public var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    public var receipt: AccessRequestReceipt? {
        if case let .confirmed(receipt) = write.phase {
            return receipt
        }
        return nil
    }

    public var draft: AccessAskDraft? {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let section, choices.contains(section), text.utf16.count <= AccessAskDraft.noteLimit else { return nil }
        return AccessAskDraft(section: section, note: text.isEmpty ? nil : text)
    }

    public func load() async {
        guard context.isCurrent() else { return }
        // A 403 here only hides the card, so it is not a sign the account's access changed.
        let problem = await pending.load { await context.api.pendingAccessRequests(context.scope) }
        guard context.isCurrent() else { return }
        if let problem, [.signedOut, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }

    public func send() async {
        guard context.isCurrent(), let next = write.unconfirmedDraft ?? draft else { return }
        await write.send(next)
        guard context.isCurrent() else { return }
        if write.isSaved {
            await load()
        } else if case let .refused(problem) = write.phase {
            context.noteEmployeeProblem(problem)
            if problem.kind == .conflict {
                await load()
            }
        }
    }

    public func reset() {
        guard !isLocked else { return }
        if write.isSaved {
            section = nil
            note = ""
        }
        write.clear()
    }
}
