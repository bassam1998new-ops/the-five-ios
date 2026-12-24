#if DEBUG
@testable import DesignSystem
import Testing

struct TakeoverJourneyDinaConversationTests {
    @Test func blankDraftDoesNotCreateATurn() {
        var conversation = TakeoverJourneyDinaConversation()
        #expect(!conversation.submit(" \n "))
        #expect(conversation.turns.isEmpty)
    }

    @Test func aPromptIsOnlyAStringUntilExplicitSend() {
        var conversation = TakeoverJourneyDinaConversation()
        let prompt = TakeoverJourneyDinaConversation.prompt(.leave, arabic: false)
        #expect(conversation.turns.isEmpty)
        #expect(conversation.submit(prompt))
        #expect(conversation.turns.count == 1)
        #expect(conversation.turns[0].destination == .leave)
    }

    @Test func exactBilingualShortcutsResolveWithoutInventingAnAnswer() {
        var conversation = TakeoverJourneyDinaConversation()
        #expect(conversation.submit("عرض إجازاتي"))
        #expect(conversation.submit("Request leave"))
        #expect(conversation.submit("طلب إجازة"))
        #expect(conversation.submit("How many days are left?"))
        #expect(conversation.turns.map(\.destination) == [.leave, .request, .request, nil])
        #expect(Set(conversation.turns.map(\.id)).count == 4)
    }

    @Test func arbitraryDraftTextIsPreservedWithoutClaimingAnAction() {
        var conversation = TakeoverJourneyDinaConversation()
        let draft = "Request leave\nfor next Thursday; notify my manager."
        #expect(conversation.submit(draft))
        #expect(conversation.turns[0].text == draft)
        #expect(conversation.turns[0].destination == nil)
    }
}
#endif
