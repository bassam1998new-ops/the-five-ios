import SwiftUI

public struct FiveGlassIconButton: View {
    private let systemName: String
    private let accessibilityLabel: String
    private let action: () -> Void

    public init(systemName: String, accessibilityLabel: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            FiveSymbolImage(name: systemName)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .frame(width: 44, height: 44)
                .fiveGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(FivePressStyle())
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }
}
