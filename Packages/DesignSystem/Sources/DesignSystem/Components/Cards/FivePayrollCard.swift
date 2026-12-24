import SwiftUI

public struct FivePayrollBreakdownRow: Identifiable {
    public var id: String
    public var title: String
    public var amount: String

    public init(id: String, title: String, amount: String) {
        self.id = id
        self.title = title
        self.amount = amount
    }
}

public struct FivePayrollCard: View {
    private let period: String
    private let netPay: String
    private let status: FiveStatusKind
    private let statusLabel: String
    private let rows: [FivePayrollBreakdownRow]

    public init(
        period: String,
        netPay: String,
        status: FiveStatusKind,
        statusLabel: String,
        rows: [FivePayrollBreakdownRow]
    ) {
        self.period = period
        self.netPay = netPay
        self.status = status
        self.statusLabel = statusLabel
        self.rows = rows
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            HStack {
                Text(period)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Spacer(minLength: CGFloat.five.space8)
                FiveStatusBadge(kind: status, label: statusLabel)
            }
            Text(netPay)
                .font(Font.five.numbers(Font.five.title.weight(.bold)))
                .foregroundStyle(Color.five.ink)
            ForEach(rows) { row in
                HStack {
                    Text(row.title)
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                    Spacer(minLength: CGFloat.five.space8)
                    Text(row.amount)
                        .font(Font.five.numbers(Font.five.body))
                        .foregroundStyle(Color.five.ink)
                }
            }
        }
        .padding(CGFloat.five.cardPadding)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
        .fiveElevation(.card)
        .accessibilityElement(children: .combine)
    }
}
