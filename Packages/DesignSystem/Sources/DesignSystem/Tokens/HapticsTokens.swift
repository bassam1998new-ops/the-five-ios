import Foundation

#if os(iOS)
import UIKit
#endif

public enum FiveHaptic: String, CaseIterable, Sendable {
    case tabSwitch
    case glassPress
    case contextMenu
    case dinaStreamDone
    case approve
    case error
    case warning

    @MainActor
    public func play() {
        #if os(iOS)
        switch self {
        case .tabSwitch:
            UISelectionFeedbackGenerator().selectionChanged()
        case .glassPress:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .contextMenu:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .dinaStreamDone:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .approve:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        #endif
    }
}
