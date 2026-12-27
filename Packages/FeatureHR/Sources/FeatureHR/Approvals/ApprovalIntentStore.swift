import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// Only an original intent/key is shared, never the prior employee row or a private proof file.
enum ApprovalIntent: Equatable, Sendable {
    case decision(DecisionDraft)
    case question(AskDraft)
    case withdrawal(LeaveUndo)
}

@MainActor
@Observable
public final class ApprovalIntentStore {
    private struct Entry {
        let intent: ApprovalIntent
        let key: UUID
        var sending: Bool
        var uncertain: Bool
    }

    private let scope: SessionScope
    private let revision: Int
    private let space: HRSpace
    private var entries: [ApprovalItem.ID: Entry] = [:]
    public private(set) var isRetired = false

    public init(scope: SessionScope, authorityRevision: Int, space: HRSpace) {
        self.scope = scope
        revision = authorityRevision
        self.space = space
    }

    public func matches(scope: SessionScope, authorityRevision: Int, space: HRSpace) -> Bool {
        !isRetired && self.scope == scope && revision == authorityRevision && self.space == space
    }

    var uncertainIDs: [ApprovalItem.ID] {
        guard !isRetired else { return [] }
        return entries.filter { $0.value.uncertain && !$0.value.sending }.map(\.key)
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func intent(_ id: ApprovalItem.ID) -> ApprovalIntent? {
        isRetired ? nil : entries[id]?.intent
    }

    func isOpen(_ id: ApprovalItem.ID) -> Bool {
        !isRetired && entries[id] != nil
    }

    /// Both inbox and team leave bind the same exact key; a different draft never sends.
    /// Each caller still checks its own current page admission and server-row authority.
    func run<Receipt: Sendable>(
        _ id: ApprovalItem.ID, intent: ApprovalIntent, proposedKey: UUID, canStart: Bool,
        send: @MainActor (UUID, Bool) async -> Result<Receipt, APIProblem>
    ) async -> Result<Receipt, APIProblem> {
        guard !isRetired else { return .failure(APIProblem(.denied)) }
        let entry: Entry
        if let original = entries[id] {
            guard original.intent == intent, !original.sending else { return .failure(APIProblem(.inProgress)) }
            entry = original
        } else {
            guard canStart else { return .failure(APIProblem(.denied)) }
            entry = Entry(intent: intent, key: proposedKey, sending: false, uncertain: false)
        }
        var sending = entry
        sending.sending = true
        entries[id] = sending
        let answer = await send(entry.key, entry.uncertain)
        guard !isRetired, entries[id]?.key == entry.key else { return answer }
        switch answer {
        case .success:
            entries[id] = nil
        case let .failure(problem) where problem.kind == .savedEarlier:
            entries[id] = nil
        case let .failure(problem):
            if entry.uncertain || problem.leavesWriteUnconfirmed {
                var pending = entry
                pending.sending = false
                pending.uncertain = true
                entries[id] = pending
            } else {
                entries[id] = nil
            }
        }
        return answer
    }

    public func retire() {
        isRetired = true
        entries = [:]
    }
}

@MainActor
public final class ApprovalIntentStoreOwner {
    private var current: ApprovalIntentStore?

    public init() {}

    public func store(scope: SessionScope, authorityRevision: Int, space: HRSpace,
                      isCurrent: Bool) -> ApprovalIntentStore
    {
        guard isCurrent, space == .management else {
            let stale = ApprovalIntentStore(scope: scope, authorityRevision: authorityRevision, space: space)
            stale.retire()
            return stale
        }
        if let current, current.matches(scope: scope, authorityRevision: authorityRevision, space: space) {
            return current
        }
        retire()
        let next = ApprovalIntentStore(scope: scope, authorityRevision: authorityRevision, space: space)
        current = next
        return next
    }

    public func retire() {
        current?.retire()
        current = nil
    }
}
