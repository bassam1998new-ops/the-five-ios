import SwiftUI

public enum FiveCheckRowStyle: Sendable {
    case radio
    case checkbox
}

public struct FiveCheckRow: View {
    private let title: String
    private let isSelected: Bool
    private let style: FiveCheckRowStyle
    private let action: () -> Void

    public init(
        title: String,
        isSelected: Bool,
        style: FiveCheckRowStyle = .radio,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isSelected = isSelected
        self.style = style
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: CGFloat.five.space12) {
                if style == .checkbox {
                    checkMark
                }
                Text(title)
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if style == .radio {
                    checkMark
                }
            }
            .padding(.horizontal, CGFloat.five.space16)
            .frame(minHeight: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var checkMark: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isSelected ? Color.five.ink : Color.five.inkTertiary)
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
    }
}
