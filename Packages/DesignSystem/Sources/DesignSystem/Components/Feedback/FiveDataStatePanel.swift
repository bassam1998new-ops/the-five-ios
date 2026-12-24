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
        case .verifiedZero: "checkmark.circle"
        case .success: "checkmark.seal.fill"
        case .partial: "exclamationmark.circle.fill"
        case .unavailable: "exclamationmark.triangle.fill"
        case .offline: "wifi.slash"
        case .denied: "lock.fill"
        case .readOnly: "eye"
        }
    }

    var tint: Color {
        switch self {
        case .loading, .empty, .denied, .readOnly: Color.five.badgeDraftFg
        case .verifiedZero, .success: Color.five.badgeApprovedFg
        case .partial, .offline: Color.five.badgePendingFg
        case .unavailable: Color.five.badgeRejectedFg
        }
    }

    var medallionFill: Color {
        switch self {
        case .loading, .empty, .denied, .readOnly: Color.five.badgeDraftBg
        case .verifiedZero, .success: Color.five.badgeApprovedBg
        case .partial, .offline: Color.five.badgePendingBg
        case .unavailable: Color.five.badgeRejectedBg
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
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
            if isInline, !dynamicTypeSize.isAccessibilitySize {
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
        .overlay {
            if isInline {
                FiveRadius.continuous(FiveRadius.row)
                    .strokeBorder(
                        contrast == .increased ? Color.five.increaseContrastHairline : Color.five.hairline,
                        lineWidth: 1
                    )
            }
        }
        .fiveElevation(isInline ? .flat : .card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("data-state-\(state.rawValue)")
    }

    private var isInline: Bool {
        presentation == .inline
    }

    private var stateIcon: some View {
        // System symbols communicate state; the adjacent text provides the same meaning.
        ZStack {
            medallion
                .id(state)
                .transition(.opacity)
        }
        .animation(reduceMotion ? nil : FiveMotion.reduceMotionCrossfade, value: state)
        .accessibilityHidden(true)
    }

    private var medallion: some View {
        ZStack {
            Circle()
                .fill(state.medallionFill)
            if state == .loading {
                ProgressView()
                    .tint(state.tint)
            } else {
                Image(systemName: state.symbol)
                    .font(.system(size: isInline ? 20 : 34, weight: .medium))
                    .foregroundStyle(state.tint)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: isInline ? 38 : 76, height: isInline ? 38 : 76)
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
