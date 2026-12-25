import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("A person's app sign-in")
struct PersonAccessTests {
    private func model(
        _ person: String, as signedIn: PreviewPerson = .owner
    ) async throws -> (PersonAccessModel, StaffPage) {
        let page = try await StaffPage(signedIn)
        let id = try #require(UUID(uuidString: person))
        let model = try PersonAccessModel(context: page.context, id: id)
        await model.load()
        return (model, page)
    }

    private let newcomer = "00000000-0000-4000-8000-000000000250"

    @Test func someoneNotInvitedCanBeEmailedAndTheStateIsReadAgain() async throws {
        let (model, _) = try await model(newcomer)
        #expect(model.signIn.value?.status == .notInvited)
        #expect(model.signIn.value?.canInvite == true)
        await model.send(.email)
        #expect(model.invite == .emailSent)
        #expect(model.signIn.value?.status == .invited)
    }

    @Test func aLinkIsShownUntilThePageForgetsIt() async throws {
        let (model, _) = try await model(newcomer)
        await model.send(.link)
        guard case .link = model.invite else {
            Issue.record("no link")
            return
        }
        model.forget()
        #expect(model.invite == nil)
    }

    @Test func aLostAnswerIsNotSentAgainAndTheStateShowsWhatHappened() async throws {
        let (model, page) = try await model(newcomer)
        await page.server.failNext("/invite", .answerLost)
        await model.send(.email)
        #expect(model.invite == nil && model.write.phase == .unconfirmed)
        #expect(model.signIn.value?.status == .invited)
        let posts = await page.server.requests.count { $0.hasPrefix("POST") && $0.hasSuffix("/invite") }
        #expect(posts == 1)
    }

    @Test func someoneWhoCanSignInIsNotOfferedAnInvitation() async throws {
        let (model, _) = try await model("00000000-0000-4000-8000-000000000201")
        #expect(model.signIn.value?.canInvite == false)
    }

    @Test func aRefusalHidesTheSignInAndLeavesThePageOpen() async throws {
        let (model, page) = try await model(newcomer, as: .employee)
        #expect(model.signIn.value == nil)
        #expect(page.reported.isEmpty)
    }
}
