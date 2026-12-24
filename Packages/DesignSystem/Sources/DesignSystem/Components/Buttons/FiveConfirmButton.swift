import SwiftUI

public struct FiveConfirmButton: View {
    private let accessibilityLabel: String
    private let isLoading: Bool
    private let isDisabled: Bool
    private let action: () -> Void

    public init(
        accessibilityLabel: String,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.isLoading = isLoading
        self.isDisabled = isDisabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(fill)
                    .frame(width: 44, height: 44)
                if isLoading {
                    ProgressView()
                        .tint(Color.five.onPrimaryAction)
                } else {
                    Image(systemName: "checkmark")
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.onPrimaryAction)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(FivePressStyle())
        .disabled(isDisabled || isLoading)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }

    private var fill: Color {
        isDisabled ? Color.five.primaryActionDisabled : Color.five.primaryAction
    }
}
