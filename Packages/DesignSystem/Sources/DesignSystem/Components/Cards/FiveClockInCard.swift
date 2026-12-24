import SwiftUI

public struct FiveClockInCard: View {
    private let moduleLabel: String
    private let status: FiveStatusKind
    private let statusLabel: String
    private let shiftTime: String
    private let location: String
    private let actionTitle: String
    private let onAction: () -> Void

    public init(
        moduleLabel: String,
        status: FiveStatusKind,
        statusLabel: String,
        shiftTime: String,
        location: String,
        actionTitle: String,
        onAction: @escaping () -> Void
    ) {
        self.moduleLabel = moduleLabel
        self.status = status
        self.statusLabel = statusLabel
        self.shiftTime = shiftTime
        self.location = location
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            HStack {
                Text(moduleLabel)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Spacer(minLength: CGFloat.five.space8)
                FiveStatusBadge(kind: status, label: statusLabel)
            }
            Text(shiftTime)
                .font(Font.five.numbers(Font.five.title.weight(.bold)))
                .foregroundStyle(Color.five.ink)
            HStack(spacing: CGFloat.five.space8) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                Text(location)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            FiveButton(actionTitle, role: .primary, action: onAction)
        }
        .padding(CGFloat.five.cardPadding)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
        .fiveElevation(.card)
        .accessibilityElement(children: .contain)
    }
}
