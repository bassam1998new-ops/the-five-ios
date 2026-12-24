import SwiftUI

public struct FiveToggle: View {
    private let title: String
    @Binding private var isOn: Bool
    private let isDisabled: Bool

    public init(_ title: String, isOn: Binding<Bool>, isDisabled: Bool = false) {
        self.title = title
        _isOn = isOn
        self.isDisabled = isDisabled
    }

    public var body: some View {
        Toggle(title, isOn: $isOn)
            .font(Font.five.body)
            .foregroundStyle(isDisabled ? Color.five.inkTertiary : Color.five.ink)
            .tint(Color.five.toggleOn)
            .disabled(isDisabled)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityLabel(title)
    }
}
