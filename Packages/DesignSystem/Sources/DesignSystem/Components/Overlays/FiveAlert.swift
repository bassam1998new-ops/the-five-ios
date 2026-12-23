import SwiftUI

public struct FiveAlert: View {
    private let title: String
    private let message: String
    private let cancelTitle: String
    private let confirmTitle: String
    private let confirmRole: FiveButtonRole
    private let onCancel: () -> Void
    private let onConfirm: () -> Void

    public init(
        title: String,
        message: String,
        cancelTitle: String,
        confirmTitle: String,
        confirmRole: FiveButtonRole = .destructive,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.cancelTitle = cancelTitle
        self.confirmTitle = confirmTitle
        self.confirmRole = confirmRole
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        VStack(spacing: CGFloat.five.space16) {
            Text(title)
                .font(Font.five.sheetTitle)
                .foregroundStyle(Color.five.ink)
                .multilineTextAlignment(.center)
            Text(message)
                .font(Font.five.body)
                .foregroundStyle(Color.five.inkSecondary)
                .multilineTextAlignment(.center)
            FiveAdaptiveStack {
                FiveButton(cancelTitle, role: .secondary, action: onCancel)
                FiveButton(confirmTitle, role: confirmRole, action: onConfirm)
            }
        }
        .padding(CGFloat.five.space24)
        .fiveGlass(in: FiveRadius.continuous(32), interactive: false)
        .fiveElevation(.overlay)
        .accessibilityElement(children: .contain)
    }
}
