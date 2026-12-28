import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Testing

struct BoardRecordPresentationTests {
    @Test func initialsUseTheActualVisibleNameWithoutInventingAnIdentity() {
        #expect(BoardRecordPresentation.initials("  Nour Example ") == "NE")
        #expect(BoardRecordPresentation.initials("مها علي") == "مع")
        #expect(BoardRecordPresentation.initials("Élodie") == "É")
        #expect(BoardRecordPresentation.initials(" ") == "")
        if case .symbol("person") = BoardRecordPresentation.leading(nil) {
            // An unknown or unauthorized name is not replaced by a fabricated initial.
        } else {
            Issue.record("A missing name must use the anonymous display symbol.")
        }
    }

    @Test func assetAndProjectTonesDoNotTurnUnknownStatusIntoSuccess() {
        #expect(BoardRecordPresentation.assetTone(.inStock) == .approved)
        #expect(BoardRecordPresentation.assetTone(.assigned) == nil)
        #expect(BoardRecordPresentation.assetTone(.retired) == .draft)
        #expect(BoardRecordPresentation.assetTone(.other("future")) == .draft)
        #expect(BoardRecordPresentation.projectTone(.active) == nil)
        #expect(BoardRecordPresentation.projectTone(.done) == .approved)
        #expect(BoardRecordPresentation.projectTone(.other("future")) == .draft)
    }

    @Test func billingAndSupportDisplayStatesRemainDistinct() {
        #expect(BillingText.tone("paid") == .approved)
        #expect(BillingText.tone("past_due") == .pending)
        #expect(BillingText.tone("unknown") == .draft)
        #expect(BoardRecordPresentation.supportTone("resolved") == .approved)
        #expect(BoardRecordPresentation.supportTone("waiting") == .pending)
        #expect(BoardRecordPresentation.supportTone("unknown") == .draft)
    }
}
