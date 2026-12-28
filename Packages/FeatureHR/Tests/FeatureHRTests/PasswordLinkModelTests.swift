import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Password link")
struct PasswordLinkModelTests {
    private final class Sent {
        var addresses: [String] = []
        var failure: AuthWorkflowFailure?
        var reported: [APIProblem.Kind] = []
    }

    private func model(_ me: SignedIn, _ sent: Sent) -> PasswordLinkModel {
        PasswordLinkModel(
            api: me.api, scope: me.scope, report: { sent.reported.append($0.kind) },
            request: { address in
                sent.addresses.append(address)
                if let failure = sent.failure {
                    throw failure
                }
            }
        )
    }

    @Test func theLinkGoesToTheSignInAddressEvenWithoutARecord() async throws {
        let office = try await SignedIn(.office)
        let sent = Sent()
        let link = model(office, sent)
        #expect(!link.isOffered)
        await link.load(profileEmail: nil)
        #expect(link.isOffered)
        await link.send()
        #expect(sent.addresses == [office.person.email])
        #expect(link.outcome == .sent)
    }

    @Test func noKnownAddressMeansNoRow() async throws {
        let me = try await SignedIn(.employee)
        let link = model(me, Sent())
        await me.server.failNext("/v1/session", .answerLost)
        await link.load(profileEmail: nil)
        #expect(!link.isOffered)
    }

    @Test(arguments: [
        (AuthWorkflowFailure.rateLimited, "password.tooMany"),
        (.unavailable, "password.noAnswer"),
        (.validation, "password.refused"),
        (.updateRequired, "password.updateRequired"),
    ])
    func aFailureIsNeverShownAsSent(failure: AuthWorkflowFailure, key: String) async throws {
        let me = try await SignedIn(.employee)
        let sent = Sent()
        sent.failure = failure
        let link = model(me, sent)
        await link.load(profileEmail: nil)
        await link.send()
        #expect(link.outcome?.key == key)
        #expect(sent.reported == (failure == .updateRequired ? [.updateRequired] : []))
    }
}
