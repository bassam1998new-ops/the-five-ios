import SwiftUI

public struct FiveMenuPicker: View {
    private let title: String
    @Binding private var selection: String
    private let options: [String]
    private let isError: Bool
    private let isDisabled: Bool

    public init(
        title: String,
        selection: Binding<String>,
        options: [String],
        isError: Bool = false,
        isDisabled: Bool = false
    ) {
        self.title = title
        _selection = selection
        self.options = options
        self.isError = isError
        self.isDisabled = isDisabled
    }

    public var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button(option) {
                    selection = option
                }
            }
        } label: {
            HStack {
                Text(selection.isEmpty ? title : selection)
                    .font(Font.five.body)
                    .foregroundStyle(isDisabled ? Color.five.inkTertiary : Color.five.ink)
                Spacer(minLength: CGFloat.five.space8)
                Image(systemName: "chevron.up.chevron.down")
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, CGFloat.five.space16)
            .frame(minHeight: 44)
            .background(Color.five.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(isError ? Color.five.destructive : Color.five.hairline, lineWidth: 1)
            }
        }
        .disabled(isDisabled)
        .accessibilityLabel(title)
        .accessibilityValue(selection)
    }
}
