import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// The person's own waiting requests, and asking for one more section.
@MainActor
@Observable
public final class AccessRequestsModel {
    /// Sections a member may ask for, with the page each one opens.
    nonisolated static let sections: [(key: String, page: ManagementSpaceDestination)] = [
        ("overview", .organizationOverview), ("pipeline", .hiringPipeline), ("candidates", .candidates),
        ("roles", .roles), ("import", .imports), ("payroll", .payrollOverview), ("fingerprint", .attendance),
        ("people", .people), ("leaves", .leaves), ("documents", .documents), ("assets", .assets),
        ("projects", .projects), ("finance", .finance), ("reports", .reports), ("calendar", .calendar),
        ("archive", .archive),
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
        var sent: Set<UUID> = []
        write = SafeWrite { draft, key in
            // The server takes no retry key, so a second send first looks for the first one.
            if sent.contains(key) {
                switch await api.pendingAccessRequests(scope) {
                case let .success(items):
                    if let item = items.first(where: { $0.section == draft.section }) {
                        return .success(AccessRequestReceipt(
                            id: item.id, section: item.section, grantorCount: item.grantorCount
                        ))
                    }
                case .failure:
                    return .failure(APIProblem(.unreachable))
                }
            }
            sent.insert(key)
            return await api.createAccessRequest(scope, draft)
        }
    }

    /// Nothing is drawn for someone the server does not answer.
    public var isHidden: Bool {
        guard context.features.contains("access_requests") else { return true }
        return pending.value == nil && [.denied, .notAvailable].contains(pending.problem?.kind)
    }

    public var choices: [String] {
        let waiting = Set((pending.value ?? []).map(\.section))
        return Self.sections.filter { !context.can(.management($0.page)) && !waiting.contains($0.key) }.map(\.key)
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
        guard context.features.contains("access_requests") else { return }
        // A 403 here only hides the card, so it is not a sign the account's access changed.
        let problem = await pending.load { await context.api.pendingAccessRequests(context.scope) }
        if let problem, [.signedOut, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }

    public func send() async {
        guard let next = write.unconfirmedDraft ?? draft else { return }
        if await write.send(next) != nil {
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
        if receipt != nil {
            section = nil
            note = ""
        }
        write.clear()
    }
}
