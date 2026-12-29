@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// The preview server saves the actual fake invitation; only its email-delivery answer is unknown.
private struct UnknownInviteWire: ClientTransport {
    let server: PreviewServer

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        guard operationID == "postPeopleIdInvite", response.status == .ok, let content
        else { return (response, content) }
        let bytes = try await Data(collecting: content, upTo: 64 * 1024)
        var envelope = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        data["email"] = "unknown"
        envelope["data"] = data
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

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
        #expect(model.signIn.value?.canInvite == true && model.invitationUnconfirmed)
        #expect(!model.canStartInvitation)
        // A pending status says nothing about email delivery or the original link.
        await page.server.failNext("/sign-in", .offline)
        await model.checkInvitationStatus()
        #expect(model.signIn.problem?.kind == .unreachable && model.invitationUnconfirmed)
        await model.checkInvitationStatus()
        #expect(model.signIn.problem == nil && model.signIn.value?.status == .invited)
        model.forget()
        await model.load()
        for delivery in InviteDelivery.allCases { await model.send(delivery) }
        #expect(model.invitationUnconfirmed && !model.canStartInvitation && model.invite == nil)
        let posts = await page.server.requests.count { $0.hasPrefix("POST") && $0.hasSuffix("/invite") }
        #expect(posts == 1)
    }

    @Test func aLostReplacementStaysHeldEvenWithTheSamePendingStatus() async throws {
        let (model, page) = try await model(newcomer)
        await model.send(.link)
        guard case .link = model.invite else {
            Issue.record("no initial link")
            return
        }
        await page.server.failNext("/invite", .answerLost)
        await model.send(.newLink)
        #expect(model.invite == nil && model.invitationUnconfirmed)
        await model.checkInvitationStatus()
        #expect(model.signIn.value?.status == .invited && !model.canStartInvitation)
        for delivery in InviteDelivery.allCases { await model.send(delivery) }
        let posts = await page.server.requests.count { $0.hasPrefix("POST") && $0.hasSuffix("/invite") }
        #expect(posts == 2)
    }

    @Test func explicitlyUnknownEmailDeliveryIsNotAnInvitationRetryPermission() async throws {
        let signed = try await SignedIn(.owner, server: PreviewServer(enabling: StaffPage.features))
        let base = try await signed.context(features: [.people], space: .management)
        let api = LiveAPI(
            serverURL: signed.api.serverURL, network: signed.api.network, authorization: signed.api.authorization,
            transport: UnknownInviteWire(server: signed.server)
        )
        let context = HRFeatureContext(
            scope: base.scope, api: api, space: base.space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations, features: base.features,
            language: base.language, open: base.open, report: base.report, account: base.account
        )
        let model = try PersonAccessModel(context: context, id: #require(UUID(uuidString: newcomer)))
        await model.load()
        await model.send(.email)
        #expect(model.invite == .emailUnknown && model.invitationUnconfirmed)
        #expect(model.signIn.value?.status == .invited && !model.canStartInvitation)
        await model.checkInvitationStatus()
        model.forget()
        await model.send(.newLink)
        let posts = await signed.server.requests.count { $0.hasPrefix("POST") && $0.hasSuffix("/invite") }
        #expect(posts == 1 && model.invitationUnconfirmed && model.invite == nil)
    }

    @Test func aConfirmedLinkWaitingForStatusCannotOverlapOrReappearAfterDismissal() async throws {
        let (model, page) = try await model(newcomer)
        let hold = PreviewResponseHold()
        await page.server.failNext("/sign-in", .held(hold))
        let sending = Task { await model.send(.link) }
        defer {
            sending.cancel()
            Task { await hold.release() }
        }
        try #require(await hold.waitForArrival())
        #expect(model.isInvitationSending && !model.canStartInvitation)
        await model.send(.newLink)
        model.forget()
        await hold.release()
        await sending.value
        #expect(model.invite == nil && !model.isInvitationSending && !model.invitationUnconfirmed)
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

    @Test func aPendingInvitationCanBeReplacedAndCancelled() async throws {
        let (model, _) = try await model(newcomer)
        await model.send(.link)
        let first = model.invite
        await model.send(.newLink)
        #expect(model.invite != nil && model.invite != first)
        #expect(model.canCancelInvitation)
        await model.perform(.removeAccess)
        #expect(model.changed == .removeAccess)
        #expect(model.signIn.value?.status == .revoked)
        #expect(model.invite == nil && !model.canCancelInvitation)
    }

    @Test func aLinkedLoginCanBeResetAndALostAnswerIsCheckedWithTheSameKey() async throws {
        let (model, page) = try await model("00000000-0000-4000-8000-000000000201")
        #expect(!model.canCancelInvitation, "a linked login is removed on the website")
        await page.server.failNext("/sign-in/reset", .answerLost)
        await model.perform(.resetSignIn)
        #expect(model.changed == nil && model.change.unconfirmedDraft == .resetSignIn)
        await model.change.retry()
        #expect(model.change.isSaved)
        let keys = await page.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }
}
