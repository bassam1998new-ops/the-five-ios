import SwiftUI

public struct FiveErrorState: View {
    private let title: String
    private let explanation: String
    private let retryTitle: String
    private let onRetry: () -> Void

    public init(
        title: String,
        explanation: String,
        retryTitle: String,
        onRetry: @escaping () -> Void
    ) {
        self.title = title
        self.explanation = explanation
        self.retryTitle = retryTitle
        self.onRetry = onRetry
    }

    public var body: some View {
        VStack(spacing: CGFloat.five.space12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 28))
                .foregroundStyle(Color.five.destructive)
                .frame(width: 72, height: 72)
                .background(Color.five.destructiveTint, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(Font.five.cardTitle)
                .foregroundStyle(Color.five.ink)
                .multilineTextAlignment(.center)
            Text(explanation)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .multilineTextAlignment(.center)
            FiveButton(retryTitle, role: .secondary, action: onRetry)
        }
        .frame(maxWidth: .infinity)
        .padding(CGFloat.five.space16)
        .accessibilityElement(children: .contain)
    }
}
