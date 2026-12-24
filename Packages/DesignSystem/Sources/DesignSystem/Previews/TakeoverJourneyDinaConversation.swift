#if DEBUG
import Foundation

/// Local review state only. It never calls a model, a network route, or a leave decision.
struct TakeoverJourneyDinaConversation {
    enum Destination: Equatable, Sendable {
        case leave
        case request
    }

    struct Turn: Identifiable, Equatable, Sendable {
        let id: UUID
        let text: String
        let destination: Destination?
    }

    private(set) var turns: [Turn] = []

    static func prompt(_ destination: Destination, arabic: Bool) -> String {
        switch (destination, arabic) {
        case (.leave, false): "View my leave"
        case (.leave, true): "عرض إجازاتي"
        case (.request, false): "Request leave"
        case (.request, true): "طلب إجازة"
        }
    }

    /// A local receipt is appended only when the user explicitly sends a nonempty draft.
    /// Only the two exact supported prompts produce a single suggested destination.
    mutating func submit(_ draft: String) -> Bool {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let destination = [Destination.leave, .request].first { choice in
            [false, true].contains { arabic in
                Self.prompt(choice, arabic: arabic).caseInsensitiveCompare(trimmed) == .orderedSame
            }
        }
        turns.append(Turn(id: UUID(), text: draft, destination: destination))
        return true
    }
}
#endif
