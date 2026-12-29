import SwiftUI

public struct FiveSegmented: View {
    private let options: [String]
    @Binding private var selection: String

    public init(options: [String], selection: Binding<String>) {
        self.options = options
        _selection = selection
    }

    public var body: some View {
        FiveAdaptiveStack(horizontalSpacing: 0, verticalSpacing: CGFloat.five.space4) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Text(option)
                        .font(Font.five.secondary.weight(.semibold))
                        .foregroundStyle(selection == option ? Color.five.onPrimaryAction : Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, CGFloat.five.space4)
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                        .background {
                            if selection == option {
                                Capsule().fill(Color.five.primaryAction)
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
