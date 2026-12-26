import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Deciding access requests")
struct AccessWaitingTests {
    private func open(_ person: PreviewPerson = .owner) async throws -> (AccessWaitingModel, PreviewServer) {
        let signedIn = try await SignedIn(person)
        let model = try await AccessWaitingModel(context: signedIn.context())
        await model.load()
        return (model, signedIn.server)
    }

    @Test func anApprovedRequestLeavesTheList() async throws {
        let (model, server) = try await open()
        let first = try #require(model.waiting.value?.first)
        await model.decide(first.id, approve: true)
        #expect(model.notice == .approved)
        #expect(model.waiting.value?.contains { $0.id == first.id } == false)
        #expect(await server.writeKeys.count == 1)
    }

    @Test func aRequestForTheWebsiteOffersNoAnswer() async throws {
        let (model, _) = try await open()
        let website = try #require(model.waiting.value?.first { !$0.canDecideHere })
        #expect(model.isClosedHere(website))
    }

    @Test func aRefusalThatSendsItToTheWebsiteRemovesTheButtons() async throws {
        let (model, server) = try await open()
        let first = try #require(model.waiting.value?.first)
        await server.failNext("/decision", .refused(status: 409, code: "conflict"))
        await model.decide(first.id, approve: false)
        #expect(model.isClosedHere(first))
    }

    @Test func aLostAnswerIsCheckedWithTheSameKey() async throws {
        let (model, server) = try await open()
        let first = try #require(model.waiting.value?.first)
        await server.failNext("/decision", .answerLost)
        await model.decide(first.id, approve: false)
        #expect(model.writes[first.id]?.unconfirmedDraft != nil)
        await model.decide(first.id, approve: true)
        #expect(model.notice == .declined)
        let keys = await server.writeKeys
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1)
    }

    @Test func someoneWhoDecidesNothingSeesNothing() async throws {
        let (model, _) = try await open(.employee)
        #expect(model.waiting.value == nil)
        #expect(model.waiting.problem?.kind == .denied)
    }
}
