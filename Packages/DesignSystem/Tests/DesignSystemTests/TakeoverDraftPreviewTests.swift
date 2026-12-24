#if DEBUG
@testable import DesignSystem
import Testing

struct TakeoverDraftPreviewTests {
    @Test func unconfirmedAndDuplicateRequestsDoNotAdvance() {
        var draft = TakeoverDraftPreviewFlow()
        draft.retryRemoval()
        draft.completePreviewAttempt()
        #expect(draft.phase == .ready)
        #expect(draft.attempts == 0)

        draft.confirmRemoval()
        draft.confirmRemoval()
        draft.retryRemoval()
        #expect(draft.phase == .pending)
        #expect(draft.attempts == 1)
    }

    @Test func failedAttemptCanRetryOnceAndProduceOneReceipt() {
        var draft = TakeoverDraftPreviewFlow()
        draft.confirmRemoval()
        draft.completePreviewAttempt()
        draft.completePreviewAttempt()
        #expect(draft.phase == .failed)
        #expect(draft.attempts == 1)

        draft.retryRemoval()
        draft.retryRemoval()
        #expect(draft.phase == .pending)
        #expect(draft.attempts == 2)
        draft.completePreviewAttempt()
        draft.completePreviewAttempt()
        draft.confirmRemoval()
        draft.retryRemoval()
        #expect(draft.phase == .receipt)
        #expect(draft.attempts == 2)
    }
}
#endif
