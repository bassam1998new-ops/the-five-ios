import CoreAuth
import CoreNetwork
import Foundation

/// Taking an approval back, from one colleague's history or from the team list.
extension SafeWrite where Draft == LeaveUndo, Receipt == UUID {
    static func leaveWithdrawal(api: LiveAPI, scope: SessionScope) -> SafeWrite {
        SafeWrite { undo, key in
            await api.undoLeaveApproval(scope, key: key, undo)
        }
    }

    /// The send for this row may go out: nothing else is still waiting to be checked.
    func isOpen(to id: UUID) -> Bool {
        unconfirmedDraft.map { $0.id == id } ?? true
    }

    /// Sends the note, then reads the list again when the row moved.
    func withdraw(
        _ id: UUID, note: String, report: @MainActor (APIProblem) -> Void, reload: () async -> Void
    ) async {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let next = unconfirmedDraft ?? (text.isEmpty ? nil : LeaveUndo(id: id, note: text)) else { return }
        await send(next)
        if isSaved {
            await reload()
        } else if case let .refused(problem) = phase {
            report(problem)
            if problem.kind == .conflict {
                await reload()
            }
        }
    }
}
