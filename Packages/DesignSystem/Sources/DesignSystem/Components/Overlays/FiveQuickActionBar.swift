import SwiftUI

public struct FiveQuickAction: Identifiable {
    public var id: String
    public var systemName: String
    public var label: String
    public var action: () -> Void

    public init(id: String, systemName: String, label: String, action: @escaping () -> Void) {
        self.id = id
        self.systemName = systemName
        self.label = label
        self.action = action
    }
}

public struct FiveQuickActionBar: View {
    private let actions: [FiveQuickAction]

    public init(actions: [FiveQuickAction]) {
        self.actions = actions
    }

    public var body: some View {
        HStack(spacing: CGFloat.five.space8) {
            ForEach(actions) { item in
                Button(action: item.action) {
                    FiveSymbolImage(name: item.systemName)
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.ink)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(FivePressStyle())
                .accessibilityLabel(item.label)
            }
        }
        .padding(.horizontal, CGFloat.five.space8)
        .frame(minHeight: 58)
        .fiveGlass(in: Capsule(), interactive: true)
    }
}
