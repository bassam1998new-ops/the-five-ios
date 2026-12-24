import SwiftUI

public struct DinaThinkingPill: View {
    private let status: String

    public init(status: String) {
        self.status = status
    }

    public var body: some View {
        HStack(spacing: CGFloat.five.space8) {
            DinaOrb(size: .tab, thinking: true)
            Text(status)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.ink)
        }
        .padding(.horizontal, CGFloat.five.space12)
        .frame(minHeight: 44)
        .fiveGlass(in: Capsule(), interactive: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status)
    }
}
