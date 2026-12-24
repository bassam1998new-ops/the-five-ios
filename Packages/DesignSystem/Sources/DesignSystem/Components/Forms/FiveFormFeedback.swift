import SwiftUI

public enum FiveFormFeedbackKind: Sendable {
    case information
    case validation
    case review
}

public struct FiveFormFeedback: View {
    private let message: String
    private let kind: FiveFormFeedbackKind

    public init(_ message: String, kind: FiveFormFeedbackKind = .information) {
        self.message = message
        self.kind = kind
    }

    public var body: some View {
        HStack(alignment: .top, spacing: CGFloat.five.space8) {
            FiveSymbolImage(name: symbol)
            Text(message)
                .font(Font.five.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(kind == .validation ? Color.five.destructive : Color.five.inkSecondary)
        .padding(CGFloat.five.space12)
        .background(
            kind == .validation ? Color.five.destructiveTint : Color.five.grouped,
            in: FiveRadius.continuous(FiveRadius.chip)
        )
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch kind {
        case .information: "info.circle"
        case .validation: "exclamationmark.circle"
        case .review: "checkmark.circle"
        }
    }
}

public struct FiveFormNoteField: View {
    @Binding private var text: String
    @FocusState private var isFocused: Bool
    private let label: String
    private let hint: String?
    private let error: String?

    public init(label: String, text: Binding<String>, hint: String? = nil, error: String? = nil) {
        self.label = label
        _text = text
        self.hint = hint
        self.error = error
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextEditor(text: $text)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .scrollContentBackground(.hidden)
                .focused($isFocused)
                .frame(minHeight: 112)
                .padding(CGFloat.five.space8)
                .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
                .overlay {
                    FiveRadius.continuous(FiveRadius.row).strokeBorder(
                        ringColor,
                        lineWidth: isFocused || error != nil ? 2 : 1
                    )
                }
                .accessibilityLabel(label)
            if let hint {
                Text(hint)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            if let error {
                FiveFormFeedback(error, kind: .validation)
            }
        }
    }

    private var ringColor: Color {
        if error != nil {
            return Color.five.destructive
        }
        return isFocused ? Color.five.ink : Color.five.hairline
    }
}
