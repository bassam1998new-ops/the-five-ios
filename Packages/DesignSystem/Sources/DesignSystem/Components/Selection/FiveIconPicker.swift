import SwiftUI

public struct FiveIconPicker: View {
    private let symbols: [String]
    @Binding private var selection: String
    private let labelForSymbol: (String) -> String

    public init(
        symbols: [String],
        selection: Binding<String>,
        labelForSymbol: @escaping (String) -> String
    ) {
        self.symbols = symbols
        _selection = selection
        self.labelForSymbol = labelForSymbol
    }

    public var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
            ForEach(symbols, id: \.self) { symbol in
                Button {
                    selection = symbol
                } label: {
                    FiveSymbolImage(name: symbol)
                        .font(Font.five.title3)
                        .foregroundStyle(selection == symbol ? Color.five.onPrimaryAction : Color.five.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            selection == symbol ? Color.five.primaryAction : Color.five.surface,
                            in: FiveRadius.continuous(FiveRadius.chip)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(labelForSymbol(symbol))
                .accessibilityAddTraits(selection == symbol ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}
