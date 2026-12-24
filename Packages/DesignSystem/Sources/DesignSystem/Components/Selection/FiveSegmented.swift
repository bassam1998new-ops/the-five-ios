import SwiftUI

public struct FiveSegmented: View {
    private let options: [String]
    @Binding private var selection: String

    public init(options: [String], selection: Binding<String>) {
        self.options = options
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Text(option)
                        .font(Font.five.secondary.weight(.semibold))
                        .foregroundStyle(selection == option ? Color.five.ink : Color.five.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selection == option {
                                Capsule().fill(Color.five.elevated)
                                    .fiveElevation(.card)
                            }
                        }
                }
                .buttonStyle(.plain)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(option)
                .accessibilityAddTraits(selection == option ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(4)
        .background(Color.five.controlFill, in: Capsule())
    }
}
