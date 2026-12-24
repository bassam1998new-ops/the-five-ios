import SwiftUI

public enum FiveDataStateKind: String, CaseIterable, Sendable {
    case loading
    case empty
    case verifiedZero
    case partial
    case unavailable
    case offline
    case denied
    case readOnly
    case success

    var symbol: String {
        switch self {
        case .loading: "hourglass"
        case .empty: "tray"
        case .verifiedZero, .success: "checkmark.circle"
        case .partial: "exclamationmark.circle"
        case .unavailable: "exclamationmark.triangle"
        case .offline: "wifi.slash"
        case .denied: "lock.fill"
        case .readOnly: "eye"
        }
    }

    var tint: Color {
        switch self {
        case .loading, .empty, .readOnly: Color.five.inkSecondary
        case .verifiedZero, .success: Color.five.success
        case .partial, .offline: Color.five.warning
        case .unavailable, .denied: Color.five.destructive
        }
    }
}

/// The caller owns the verified data/permission state and supplies localized copy.
/// A recovery action is rendered only when both a title and a handler exist.
public struct FiveDataStatePanel: View {
    private let state: FiveDataStateKind
    private let title: String
    private let detail: String
    private let actionTitle: String?
    private let onAction: (() -> Void)?

    public init(
        state: FiveDataStateKind,
        title: String,
        detail: String,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.state = state
        self.title = title
        self.detail = detail
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            if state == .loading {
                ProgressView()
                    .tint(Color.five.ink)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: state.symbol)
                    .font(.title2)
                    .foregroundStyle(state.tint)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(title)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state != .loading, let actionTitle, let onAction {
                FiveButton(actionTitle, role: .secondary, action: onAction)
                    .accessibilityIdentifier("data-state-action-\(state.rawValue)")
            }
        }
        .padding(CGFloat.five.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data-state-\(state.rawValue)")
    }
}
