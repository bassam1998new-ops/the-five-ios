import SwiftUI

public enum FiveButtonRole: Sendable {
    case primary
    case secondary
    case ghost
    case destructive
}

public struct FiveButton: View {
    private let title: String
    private let role: FiveButtonRole
    private let isLoading: Bool
    private let isDisabled: Bool
    private let minimumHeight: CGFloat?
    private let systemName: String?
    private let fillsWidth: Bool
    private let action: () -> Void

    public init(
        _ title: String,
        role: FiveButtonRole = .primary,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        minimumHeight: CGFloat? = nil,
        systemName: String? = nil,
        fillsWidth: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.role = role
        self.isLoading = isLoading
        self.isDisabled = isDisabled
        self.action = action
        self.minimumHeight = minimumHeight
        self.systemName = systemName
        self.fillsWidth = fillsWidth
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                HStack(spacing: CGFloat.five.space8) {
                    if let systemName {
                        FiveSymbolImage(name: systemName)
                    }
                    Text(title)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(fillsWidth ? Font.five.button : Font.five.secondary.weight(.semibold))
                .opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView()
                        .tint(foreground)
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, CGFloat.five.space16)
            .padding(.vertical, CGFloat.five.space4)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: height)
            .background(background, in: FiveRadius.continuous(FiveRadius.chip))
            .overlay {
                if role == .secondary || role == .destructive {
                    FiveRadius.continuous(FiveRadius.chip).strokeBorder(border, lineWidth: 1)
                }
            }
        }
        .buttonStyle(FivePressStyle())
        .disabled(!FiveButtonState.resolved(isLoading: isLoading, isDisabled: isDisabled).allowsAction)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .fiveMinTapTarget()
    }

    private var height: CGFloat {
        let normal = role == .primary && fillsWidth ? FiveButtonMetrics.primaryHeight : CGFloat.five.minTapTarget
        return max(minimumHeight ?? 0, normal)
    }

    private var foreground: Color {
        if isDisabled {
            return Color.five.inkSecondary
        }
        switch role {
        case .primary:
            return Color.five.onPrimaryAction
        case .secondary:
            return Color.five.badgeAccentFg
        case .ghost:
            return Color.five.ink
        case .destructive:
            return Color.five.destructive
        }
    }

    private var background: Color {
        if isDisabled {
            return Color.five.primaryActionDisabled.opacity(role == .primary ? 1 : 0.35)
        }
        switch role {
        case .primary:
            return Color.five.primaryAction
        case .secondary:
            return Color.five.surface
        case .ghost:
            return Color.clear
        case .destructive:
            return Color.five.surface
        }
    }

    private var border: Color {
        role == .destructive ? Color.five.destructiveTint : Color.five.hairline
    }
}
