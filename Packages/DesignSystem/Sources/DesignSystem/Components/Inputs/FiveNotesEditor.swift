import SwiftUI

public struct FiveNotesEditor: View {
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
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            TextEditor(text: $text)
                .font(Font.five.body)
                .foregroundStyle(isDisabled ? Color.five.inkTertiary : Color.five.ink)
                .focused($isFocused)
                .disabled(isDisabled)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 160)
                .padding(CGFloat.five.space12)
                .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.notes))
                .overlay {
                    FiveRadius.continuous(FiveRadius.notes)
                        .strokeBorder(ringColor, lineWidth: isFocused || error != nil ? 2 : 1)
                }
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
}
