import SwiftUI

public struct FiveLockedState: View {
    private let title: String
    private let explanation: String
    private let askDinaTitle: String
    private let onAskDina: () -> Void

    public init(
        title: String,
        explanation: String,
        askDinaTitle: String,
        onAskDina: @escaping () -> Void
    ) {
        self.title = title
        self.explanation = explanation
        self.askDinaTitle = askDinaTitle
        self.onAskDina = onAskDina
    }

    public var body: some View {
        VStack(spacing: CGFloat.five.space12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 28))
                .foregroundStyle(Color.five.ink)
                .frame(width: 72, height: 72)
                .background(Color.five.grouped, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(Font.five.cardTitle)
                .foregroundStyle(Color.five.ink)
                .multilineTextAlignment(.center)
            Text(explanation)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .multilineTextAlignment(.center)
            FiveButton(askDinaTitle, role: .ghost, action: onAskDina)
        }
        .frame(maxWidth: .infinity)
        .padding(CGFloat.five.space16)
        .accessibilityElement(children: .contain)
    }
}
