import SwiftUI

public struct FiveEmptyState: View {
    private let systemName: String
    private let title: String
    private let subtitle: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        systemName: String,
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.systemName = systemName
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: CGFloat.five.space12) {
            FiveSymbolImage(name: systemName, rendering: .hierarchical)
                .font(.system(size: 28))
                .foregroundStyle(Color.five.inkSecondary)
                .frame(width: 72, height: 72)
                .background(Color.five.grouped, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(Font.five.cardTitle)
                .foregroundStyle(Color.five.ink)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                FiveButton(actionTitle, role: .primary, action: action)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(CGFloat.five.space16)
        .accessibilityElement(children: .combine)
    }
}
