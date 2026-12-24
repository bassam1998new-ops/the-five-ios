import SwiftUI

public struct FiveModuleCard: View {
    private let title: String
    private let systemName: String
    private let accent: Color
    private let action: () -> Void

    public init(title: String, systemName: String, accent: Color, action: @escaping () -> Void = {}) {
        self.title = title
        self.systemName = systemName
        self.accent = accent
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(Font.five.cardTitle)
                    .foregroundStyle(Color.five.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: CGFloat.five.space8)
                FiveSymbolImage(name: systemName, rendering: .hierarchical)
                    .font(.system(size: 28))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
            .padding(CGFloat.five.cardPadding)
            .frame(maxWidth: .infinity, minHeight: 122, alignment: .topLeading)
            .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
            .fiveElevation(.card)
        }
        .buttonStyle(FivePressStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }
}
