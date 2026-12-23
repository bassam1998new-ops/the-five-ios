import SwiftUI

public enum FiveDateChipState: Sendable {
    case normal
    case selected
    case error
}

public struct FiveDateChip: View {
    private let date: Date
    private let locale: Locale
    private let state: FiveDateChipState
    private let action: () -> Void

    public init(
        date: Date,
        locale: Locale,
        state: FiveDateChipState = .normal,
        action: @escaping () -> Void = {}
    ) {
        self.date = date
        self.locale = locale
        self.state = state
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: CGFloat.five.space8) {
                Image(systemName: "calendar")
                    .accessibilityHidden(true)
                Text(FiveDateChipFormat.string(for: date, locale: locale))
                    .font(Font.five.numbers(Font.five.secondary))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, CGFloat.five.space12)
            .frame(minHeight: 40)
            .background(background, in: Capsule())
            .overlay {
                Capsule().strokeBorder(border, lineWidth: 1)
            }
        }
        .buttonStyle(FivePressStyle())
        .fiveMinTapTarget()
        .accessibilityLabel(FiveDateChipFormat.string(for: date, locale: locale))
    }

    private var foreground: Color {
        switch state {
        case .normal:
            Color.five.ink
        case .selected:
            Color.five.onPrimaryAction
        case .error:
            Color.five.destructive
        }
    }

    private var background: Color {
        switch state {
        case .normal:
            Color.five.surface
        case .selected:
            Color.five.primaryAction
        case .error:
            Color.five.destructiveTint
        }
    }

    private var border: Color {
        switch state {
        case .normal:
            Color.five.hairline
        case .selected:
            Color.five.primaryAction
        case .error:
            Color.five.destructive
        }
    }
}
