import SwiftUI

public struct FiveDecisionRow: View {
    private let approveTitle: String
    private let rejectTitle: String
    private let approveLoading: Bool
    private let rejectLoading: Bool
    private let approveDisabled: Bool
    private let rejectDisabled: Bool
    private let onApprove: () -> Void
    private let onReject: () -> Void

    public init(
        approveTitle: String,
        rejectTitle: String,
        approveLoading: Bool = false,
        rejectLoading: Bool = false,
        approveDisabled: Bool = false,
        rejectDisabled: Bool = false,
        onApprove: @escaping () -> Void,
        onReject: @escaping () -> Void
    ) {
        self.approveTitle = approveTitle
        self.rejectTitle = rejectTitle
        self.approveLoading = approveLoading
        self.rejectLoading = rejectLoading
        self.approveDisabled = approveDisabled
        self.rejectDisabled = rejectDisabled
        self.onApprove = onApprove
        self.onReject = onReject
    }

    public var body: some View {
        FiveAdaptiveStack(horizontalSpacing: 10) {
            FiveButton(
                approveTitle,
                role: .primary,
                isLoading: approveLoading,
                isDisabled: approveDisabled,
                action: onApprove
            )
            FiveButton(
                rejectTitle,
                role: .destructive,
                isLoading: rejectLoading,
                isDisabled: rejectDisabled,
                minimumHeight: FiveButtonMetrics.primaryHeight,
                action: onReject
            )
        }
    }
}
