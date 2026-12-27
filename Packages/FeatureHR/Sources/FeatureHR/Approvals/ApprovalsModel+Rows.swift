import CoreNetwork
import Foundation

extension ApprovalsModel {
    /// The rows under the filters, newest first, without the ones waiting to be checked.
    var rows: [ApprovalItem] {
        guard isCurrent() else { return [] }
        let waiting = Set(unconfirmed.map(\.id))
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (load.value ?? []).filter { item in
            !waiting.contains(item.id) && (kind == nil || item.id.kind == kind)
                && (text.isEmpty || item.number.localizedCaseInsensitiveContains(text)
                    || item.personName?.localizedStandardContains(text) == true)
        }
    }

    func count(_ kind: ApprovalItem.Kind?) -> Int {
        isCurrent() ? (load.value ?? []).filter { kind == nil || $0.id.kind == kind }.count : 0
    }

    func item(_ id: ApprovalItem.ID) -> ApprovalItem? {
        guard isCurrent() else { return nil }
        return load.value?.first { $0.id == id }
    }

    /// A new action can never start from an unconfirmed or stale held row.
    func currentItem(_ id: ApprovalItem.ID) -> ApprovalItem? {
        guard isCurrent(), !load.isLoading, load.problem == nil else { return nil }
        return load.value?.first { $0.id == id }
    }

    func canRecoverOriginal(_ id: ApprovalItem.ID) -> Bool {
        guard isCurrent(), !load.isLoading, load.problem == nil, load.value != nil,
              intents.intent(id) != nil, source == .inbox || id.kind == .leave else { return false }
        // A still-visible pending row explicitly refused for this caller does not re-admit a write.
        // An absent or terminal row may be the exact already-committed original, checked by its key.
        if let item = currentItem(id) {
            switch item {
            case let .leave(request) where request.status == .pending && !request.canDecide: return false
            case let .details(request) where request.status == .pending && !request.canDecide: return false
            case let .service(request) where request.status == .pending && !request.canDecide: return false
            default: break
            }
        }
        return true
    }
}
