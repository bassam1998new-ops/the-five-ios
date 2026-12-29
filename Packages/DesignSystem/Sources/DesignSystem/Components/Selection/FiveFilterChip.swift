import SwiftUI

public struct FiveFilterChip: View {
    private let title: String
    private let isActive: Bool
    private let action: () -> Void

    public init(_ title: String, isActive: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isActive = isActive
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(isActive ? Color.five.onPrimaryAction : Color.five.ink)
                .padding(.horizontal, CGFloat.five.space12)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, CGFloat.five.space4)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .background(isActive ? Color.five.primaryAction : Color.five.surface, in: Capsule())
                .overlay {
                    if !isActive {
                        Capsule().strokeBorder(Color.five.hairline, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(FivePressStyle())
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }
}
