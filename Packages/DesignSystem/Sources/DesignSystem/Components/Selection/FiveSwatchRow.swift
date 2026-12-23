import SwiftUI

public struct FiveSwatchRow: View {
    private let colors: [Color]
    @Binding private var selection: Int
    private let labels: [String]

    public init(colors: [Color], selection: Binding<Int>, labels: [String]) {
        self.colors = colors
        _selection = selection
        self.labels = labels
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(colors.enumerated()), id: \.offset) { index, color in
                Button {
                    selection = index
                } label: {
                    Circle()
                        .fill(color)
                        .frame(width: 27, height: 27)
                        .overlay {
                            if selection == index {
                                Circle()
                                    .strokeBorder(Color.five.ink, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label(at: index))
                .accessibilityAddTraits(selection == index ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private func label(at index: Int) -> String {
        if labels.indices.contains(index) {
            return labels[index]
        }
        return "Swatch \(index + 1)"
    }
}
