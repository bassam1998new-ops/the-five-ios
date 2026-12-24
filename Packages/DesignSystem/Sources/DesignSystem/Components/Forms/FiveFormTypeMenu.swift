import SwiftUI

/// Native short-list selection. IDs are independent from localized labels.
public struct FiveFormTypeMenu: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding private var selection: String?
    private let title: String
    private let placeholder: String
    private let options: [FiveFormOption]
    private let error: String?
    private let identifier: String?

    public init(
        title: String,
        placeholder: String,
        options: [FiveFormOption],
        selection: Binding<String?>,
        error: String? = nil,
        identifier: String? = nil
    ) {
        self.title = title
        self.placeholder = placeholder
        self.options = options
        _selection = selection
        self.error = error
        self.identifier = identifier
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(title)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            Menu {
                ForEach(options) { option in
                    Button {
                        guard option.isEnabled, selection != option.id else { return }
                        selection = option.id
                    } label: {
                        if selection == option.id {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                    .disabled(!option.isEnabled)
                    .accessibilityAddTraits(selection == option.id ? .isSelected : [])
                    .accessibilityIdentifier("five.forms.option.\(option.id)")
                }
            } label: {
                HStack(spacing: CGFloat.five.space12) {
                    Text(summary)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(selectedOption == nil ? Color.five.inkSecondary : Color.five.ink)
                        .contentTransition(.opacity)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: summary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    FiveSymbolImage(name: "chevron.up.chevron.down")
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .padding(.horizontal, CGFloat.five.space16)
                .padding(.vertical, CGFloat.five.space12)
                .frame(minHeight: CGFloat.five.rowMinHeight)
                .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
                .overlay {
                    FiveRadius.continuous(FiveRadius.row)
                        .strokeBorder(error == nil ? Color.five.inkSecondary : Color.five.destructive, lineWidth: 1)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title)
            .accessibilityValue(summary)
            .accessibilityIdentifier(identifier ?? "five.forms.type")
            if let error {
                FiveFormFeedback(error, kind: .validation)
            }
        }
    }

    private var selectedOption: FiveFormOption? {
        options.first { $0.id == selection && $0.isEnabled }
    }

    private var summary: String {
        selectedOption?.title ?? placeholder
    }
}
