import SwiftUI

public struct FiveGroupedRow: Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var showsChevron: Bool

    public init(id: String, title: String, subtitle: String? = nil, showsChevron: Bool = true) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.showsChevron = showsChevron
    }
}

public struct FiveGroupedCard: View {
    private let rows: [FiveGroupedRow]
    private let onSelect: (FiveGroupedRow) -> Void

    public init(rows: [FiveGroupedRow], onSelect: @escaping (FiveGroupedRow) -> Void = { _ in }) {
        self.rows = rows
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                Button {
                    onSelect(row)
                } label: {
                    HStack(spacing: CGFloat.five.space12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .font(Font.five.rowTitle)
                                .foregroundStyle(Color.five.ink)
                            if let subtitle = row.subtitle {
                                Text(subtitle)
                                    .font(Font.five.secondary)
                                    .foregroundStyle(Color.five.inkSecondary)
                            }
                        }
                        Spacer(minLength: CGFloat.five.space8)
                        if row.showsChevron {
                            FiveSymbolImage(name: "chevron.forward")
                                .foregroundStyle(Color.five.chevron)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, CGFloat.five.space16)
                    .frame(minHeight: row.subtitle == nil ? 56 : 64)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.title)
                if index < rows.count - 1 {
                    Divider()
                        .overlay(Color.five.hairline)
                        .padding(.leading, CGFloat.five.space16)
                }
            }
        }
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.groupedCard))
        .fiveElevation(.card)
    }
}
