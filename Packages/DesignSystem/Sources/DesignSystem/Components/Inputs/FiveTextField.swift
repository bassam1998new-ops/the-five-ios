import SwiftUI

public struct FiveTextField: View {
    private let label: String
    @Binding private var text: String
    private let error: String?
    private let isDisabled: Bool
    @FocusState private var isFocused: Bool

    public init(
        label: String,
        text: Binding<String>,
        error: String? = nil,
        isDisabled: Bool = false
    ) {
        self.label = label
        _text = text
        self.error = error
        self.isDisabled = isDisabled
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            HStack(spacing: CGFloat.five.space8) {
                Text(label)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                TextField("", text: $text)
                    .font(Font.five.body)
                    .foregroundStyle(isDisabled ? Color.five.inkTertiary : Color.five.ink)
                    .focused($isFocused)
                    .disabled(isDisabled)
            }
            .padding(.horizontal, CGFloat.five.space16)
            .frame(minHeight: 56)
            .background(Color.five.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(ringColor, lineWidth: isFocused || error != nil ? 2 : 1)
            }
            .shadow(color: haloColor, radius: isFocused ? 8 : 0)
            if let error {
                Text(error)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.destructive)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(text)
    }

    private var ringColor: Color {
        if error != nil {
            return Color.five.destructive
        }
        if isFocused {
            return Color.five.ink
        }
        return Color.five.hairline
    }

    private var haloColor: Color {
        isFocused ? Color.five.ink.opacity(0.12) : .clear
    }
}
