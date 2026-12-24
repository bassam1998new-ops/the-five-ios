#if DEBUG
@testable import DesignSystem
import Foundation
import Testing

struct TakeoverJourneyStateTests {
    @Test func reviewBackAndCancelKeepDraftAndListScope() {
        var state = TakeoverJourneySession(start: .leave)
        state.query = "Annual"
        state.filter = .approved
        state.pageLimit = 6
        state.listAnchor = 3
        state.openRequest()
        state.draft.typeID = "sample-annual"
        state.draft.note = "Local note"
        state.beginReview()
        #expect(state.hrPath.last == .reviewLeave)
        state.editReview()
        #expect(state.draft.note == "Local note")
        state.cancelRequest()
        #expect(state.hrPath == [.myLeave])
        #expect(state.records(arabic: false).count == 6)
        #expect(state.query == "Annual")
        #expect(state.filter == .approved)
        #expect(state.pageLimit == 6)
        #expect(state.listAnchor == 3)
    }

    @Test func oneLocalReceiptUsesExactReviewedDraft() throws {
        var state = TakeoverJourneySession(start: .request)
        state.draft.typeID = "sample-unpaid"
        state.draft.note = "Synthetic sample"
        state.beginReview()
        state.submitReview()
        state.submitReview()

        let samples = state.records(arabic: false).filter(\.isLocalSample)
        #expect(samples.count == 1)
        let saved = try #require(samples.first)
        #expect(saved.type == "Unpaid leave")
        #expect(saved.note == "Synthetic sample")
        #expect(saved.days == nil)
        #expect(saved.status == .draft)
        #expect(state.hrPath == [.myLeave, .leaveReceipt(saved.id)])

        state.showReceiptRecord(saved.id)
        #expect(state.hrPath == [.myLeave, .leaveDetail(saved.id)])
        state.returnToList()
        #expect(state.hrPath == [.myLeave])
        #expect(state.records(arabic: true).first?.id == saved.id)
        #expect(state.records(arabic: true).first?.type == "إجازة بدون راتب")
    }

    @Test func onlyValidUnchangedSnapshotCanBeSaved() {
        var state = TakeoverJourneySession(start: .request)
        state.draft.typeID = "sample-other"
        state.beginReview()
        #expect(state.hrPath.last == .requestLeave)

        state.draft.typeID = "sample-annual"
        state.draft.range = FiveFormDateRange(
            start: Date(timeIntervalSince1970: 172_800),
            end: Date(timeIntervalSince1970: 86400)
        )
        state.beginReview()
        #expect(state.hrPath.last == .requestLeave)

        state.draft.range = FiveFormDateRange(
            start: Date(timeIntervalSince1970: 86400),
            end: Date(timeIntervalSince1970: 172_800)
        )
        state.beginReview()
        state.draft.note = "Changed after review"
        state.submitReview()
        #expect(state.hrPath.last == .reviewLeave)
        #expect(state.records(arabic: false).count == 6)
    }

    @Test func refreshPreservesExpandedLocalScope() {
        var state = TakeoverJourneySession(start: .leave)
        state.pageLimit = 6
        state.listAnchor = 6
        state.refreshList(arabic: false)
        #expect(state.pageLimit == 6)
        #expect(state.listAnchor == 6)
        state.signOut()
        #expect(!state.authenticated)
        #expect(state.hrPath.isEmpty)
    }
}
#endif
