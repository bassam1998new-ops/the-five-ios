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
    private let action: () -> Void

    public init(
        _ title: String,
        role: FiveButtonRole = .primary,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        minimumHeight: CGFloat? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.role = role
        self.isLoading = isLoading
        self.isDisabled = isDisabled
        self.action = action
        self.minimumHeight = minimumHeight
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                Text(title)
                    .font(Font.five.button)
                    .opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView()
                        .tint(foreground)
                }
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(.horizontal, CGFloat.five.space16)
            .background(background, in: Capsule())
            .overlay {
                if role == .secondary || role == .ghost {
                    Capsule().strokeBorder(border, lineWidth: 1)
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
        max(minimumHeight ?? 0, role == .primary ? FiveButtonMetrics.primaryHeight : CGFloat.five.minTapTarget)
    }

    private var foreground: Color {
        if isDisabled {
            return Color.five.inkTertiary
        }
        switch role {
        case .primary:
            return Color.five.onPrimaryAction
        case .secondary, .ghost:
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
            return Color.five.destructiveTint
        }
    }

    private var border: Color {
        role == .ghost ? Color.clear : Color.five.hairline
    }
}
