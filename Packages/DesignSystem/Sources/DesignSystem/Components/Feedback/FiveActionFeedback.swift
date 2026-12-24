import Accessibility
import Foundation
import SwiftUI

/// A verified, user-initiated result. Keep its identifier stable across renders.
public struct FiveActionFeedback: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case success
        case failure
        case warning
        case information

        var haptic: FiveHaptic? {
            switch self {
            case .success: .approve
            case .failure: .error
            case .warning: .warning
            case .information: nil
            }
        }
    }

    public let id: UUID
    public let kind: Kind
    public let announcement: String

    public init(id: UUID, kind: Kind, announcement: String) {
        self.id = id
        self.kind = kind
        self.announcement = announcement
    }
}

/// Scoped to one mounted parent: no announcement on appearance or a replayed result.
struct FiveActionFeedbackGate {
    private var observed = false
    private var seen = Set<UUID>()

    mutating func shouldDeliver(_ id: UUID?) -> Bool {
        let wasObserved = observed
        observed = true
        guard let id else {
            return false
        }
        let isNew = seen.insert(id).inserted
        return wasObserved && isNew
    }
}

public extension View {
    /// Attach once to the stable owner of a user action, not separately to its result views.
    /// Visible, localized status remains mandatory; feedback is supplementary.
    func fiveActionFeedback(_ event: FiveActionFeedback?) -> some View {
        modifier(FiveActionFeedbackModifier(event: event))
    }
}

private struct FiveActionFeedbackModifier: ViewModifier {
    let event: FiveActionFeedback?
    @State private var gate = FiveActionFeedbackGate()

    func body(content: Content) -> some View {
        content.onChange(of: event?.id, initial: true) { _, id in
            guard gate.shouldDeliver(id), let event else {
                return
            }
            event.kind.haptic?.play()
            if !event.announcement.isEmpty {
                AccessibilityNotification.Announcement(event.announcement).post()
            }
        }
    }
}
