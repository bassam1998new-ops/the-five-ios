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
    @Environment(\.locale) private var locale
    @Binding private var text: String
    @FocusState private var isFocused: Bool
    private let externalFocus: FocusState<Bool>.Binding?
    private let label: String
    private let hint: String?
    private let error: String?
    private let identifier: String?

    public init(
        label: String,
        text: Binding<String>,
        hint: String? = nil,
        error: String? = nil,
        identifier: String? = nil,
        focus: FocusState<Bool>.Binding? = nil
    ) {
        self.label = label
        _text = text
        self.hint = hint
        self.error = error
        self.identifier = identifier
        externalFocus = focus
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(hint ?? label), axis: .vertical)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .textFieldStyle(.plain)
                .lineLimit(2 ... 5)
                .focused(focus)
                .padding(CGFloat.five.space16)
                .frame(minHeight: 72, alignment: .topLeading)
                .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
                .overlay {
                    FiveRadius.continuous(FiveRadius.row).strokeBorder(
                        ringColor,
                        lineWidth: focus.wrappedValue || error != nil ? 2 : 1
                    )
                }
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier ?? "five.forms.note")
            #if os(iOS)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(FiveTypography.isArabic(locale) ? "تم" : "Done") {
                            focus.wrappedValue = false
                        }
                        .disabled(!focus.wrappedValue)
                    }
                }
            #endif
            if let error {
                FiveFormFeedback(error, kind: .validation)
            }
        }
    }

    private var focus: FocusState<Bool>.Binding {
        externalFocus ?? $isFocused
    }

    private var ringColor: Color {
        if error != nil {
            return Color.five.destructive
        }
        return focus.wrappedValue ? Color.five.ink : Color.five.inkSecondary
    }
}
