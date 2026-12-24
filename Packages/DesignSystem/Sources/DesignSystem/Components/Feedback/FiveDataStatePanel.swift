import SwiftUI

public enum FiveDataStateKind: String, CaseIterable, Hashable, Sendable {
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

public enum FiveDataStatePresentation: Equatable, Sendable {
    /// The resource has no usable content, so this panel occupies the content surface.
    case surface
    /// Authorized content remains visible; the panel explains its limitation.
    case inline
}

/// The caller owns the verified data/permission state and supplies localized copy.
/// A recovery action is rendered only when both a title and a handler exist.
public struct FiveDataStatePanel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let state: FiveDataStateKind
    private let title: String
    private let detail: String
    private let presentation: FiveDataStatePresentation
    private let actionTitle: String?
    private let onAction: (() -> Void)?

    public init(
        state: FiveDataStateKind,
        title: String,
        detail: String,
        presentation: FiveDataStatePresentation = .surface,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.state = state
        self.title = title
        self.detail = detail
        self.presentation = presentation
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: isInline ? .leading : .center, spacing: CGFloat.five.space12) {
            if isInline && !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: CGFloat.five.space12) {
                    stateIcon
                    stateCopy
                }
            } else {
                stateIcon
                stateCopy
            }
            if state != .loading, let actionTitle, let onAction {
                FiveButton(
                    actionTitle,
                    role: state == .unavailable && !isInline ? .primary : .secondary,
                    action: onAction
                )
                .accessibilityIdentifier("data-state-action-\(state.rawValue)")
            }
        }
        .padding(isInline ? CGFloat.five.space12 : CGFloat.five.cardPadding)
        .frame(maxWidth: .infinity, alignment: isInline ? .leading : .center)
        .background(
            isInline ? Color.five.grouped : Color.five.surface,
            in: FiveRadius.continuous(isInline ? FiveRadius.row : FiveRadius.card)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data-state-\(state.rawValue)")
    }

    private var isInline: Bool {
        presentation == .inline
    }

    @ViewBuilder
    private var stateIcon: some View {
        if state == .loading {
            ProgressView()
                .tint(Color.five.ink)
                .accessibilityHidden(true)
        } else {
            Image(systemName: state.symbol)
                .font(isInline ? .title3 : .title2)
                .foregroundStyle(state.tint)
                .accessibilityHidden(true)
        }
    }

    private var stateCopy: some View {
        VStack(alignment: isInline ? .leading : .center, spacing: CGFloat.five.space4) {
            Text(title)
                .font(isInline ? Font.five.headline : Font.five.title3)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(isInline ? .leading : .center)
        .frame(maxWidth: .infinity, alignment: isInline ? .leading : .center)
    }
}
