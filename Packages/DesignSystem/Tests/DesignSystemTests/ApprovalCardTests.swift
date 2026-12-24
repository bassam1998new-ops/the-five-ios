@testable import DesignSystem
import Testing

struct ApprovalCardTests {
    @Test func accessibilityActionNamesAreApproveAndReject() {
        #expect(FiveApprovalAccessibility.approveActionName == "Approve")
        #expect(FiveApprovalAccessibility.rejectActionName == "Reject")
        #expect(FiveApprovalAccessibility.approveActionName != FiveApprovalAccessibility.rejectActionName)
    }

    @Test func combinedLabelIncludesNameTypeAndStatus() {
        let label = FiveApprovalAccessibility.combinedLabel(
            name: "Noura",
            type: "Leave",
            duration: "3 days",
            status: "Pending"
        )
        #expect(label.contains("Noura"))
        #expect(label.contains("Leave"))
        #expect(label.contains("3 days"))
        #expect(label.contains("Pending"))
    }
}
