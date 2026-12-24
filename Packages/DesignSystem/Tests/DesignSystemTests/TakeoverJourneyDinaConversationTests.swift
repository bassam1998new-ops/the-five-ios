#if DEBUG
@testable import DesignSystem
import Testing

struct TakeoverJourneyDinaConversationTests {
    @Test func blankDraftDoesNotCreateATurn() {
        var conversation = TakeoverJourneyDinaConversation()
        let accepted = conversation.submit(" \n ")
        #expect(!accepted)
        #expect(conversation.turns.isEmpty)
    }

    @Test func aPromptIsOnlyAStringUntilExplicitSend() {
        var conversation = TakeoverJourneyDinaConversation()
        let prompt = TakeoverJourneyDinaConversation.prompt(.leave, arabic: false)
        #expect(conversation.turns.isEmpty)
        let accepted = conversation.submit(prompt)
        #expect(accepted)
        #expect(conversation.turns.count == 1)
        #expect(conversation.turns[0].destination == .leave)
    }

    @Test func exactBilingualShortcutsResolveWithoutInventingAnAnswer() {
        var conversation = TakeoverJourneyDinaConversation()
        let viewArabic = conversation.submit("عرض إجازاتي")
        #expect(viewArabic)
        let requestEnglish = conversation.submit("Request leave")
        #expect(requestEnglish)
        let requestArabic = conversation.submit("طلب إجازة")
        #expect(requestArabic)
        let unsupported = conversation.submit("How many days are left?")
        #expect(unsupported)
        #expect(conversation.turns.map(\.destination) == [.leave, .request, .request, nil])
        #expect(Set(conversation.turns.map(\.id)).count == 4)
    }

    @Test func arbitraryDraftTextIsPreservedWithoutClaimingAnAction() {
        var conversation = TakeoverJourneyDinaConversation()
        let draft = "Request leave\nfor next Thursday; notify my manager."
        let accepted = conversation.submit(draft)
        #expect(accepted)
        #expect(conversation.turns[0].text == draft)
        #expect(conversation.turns[0].destination == nil)
    }
}
#endif
