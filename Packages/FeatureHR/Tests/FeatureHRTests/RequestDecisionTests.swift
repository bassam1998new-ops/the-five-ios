import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("Deciding requests to People HR")
@MainActor
struct RequestDecisionTests {
    private func inbox(_ server: PreviewServer = PreviewServer()) async throws -> ApprovalsModel {
        let owner = try await SignedIn(.owner, server: server)
        let model = try await ApprovalsModel(source: .inbox, context: owner.context())
        await model.reload()
        return model
    }

    private func item(_ model: ApprovalsModel, _ kind: ApprovalItem.Kind) throws -> ApprovalItem {
        try #require(model.load.value?.first { $0.id.kind == kind })
    }

    @Test func theInboxHoldsThemForPeopleHRAlone() async throws {
        let model = try await inbox()
        #expect(model.count(.details) == 1 && model.count(.service) == 2)
        let lead = try await SignedIn(.lead)
        let team = try await ApprovalsModel(source: .inbox, context: lead.context())
        await team.reload()
        #expect(team.load.problem == nil)
        #expect(team.count(.details) == 0 && team.count(.service) == 0 && team.count(nil) > 0)
    }

    @Test func refusingNeedsAReasonAndALostAnswerIsCheckedWithTheSameKey() async throws {
        let server = PreviewServer()
        let model = try await inbox(server)
        let id = try item(model, .details).id
        await model.decide(id, .reject, note: "  ")
        #expect(await server.writeKeys.isEmpty)
        await server.failNext("/decision", .answerLost)
        await model.decide(id, .reject, note: "The number is already right.")
        #expect(model.unconfirmed.map(\.id) == [id])
        await model.writes[id]?.retry()
        #expect(model.unconfirmed.isEmpty && model.item(id) == nil)
        let keys = await server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
    }

    @Test func aRequestSomeoneElseAnsweredSaysSo() async throws {
        let server = PreviewServer()
        let first = try await inbox(server)
        let second = try await inbox(server)
        let id = try item(first, .service).id
        await first.decide(id, .approve)
        #expect(first.notice == .decided(id, .approve))
        await second.decide(id, .reject, note: "Too late")
        #expect(second.notice == .gone(id, "That request was already answered."))
    }

    @Test func theProofOpensForWhoeverDecidesAndForItsSender() async throws {
        let model = try await inbox()
        guard case let .service(request) = try item(model, .service) else { return }
        await model.requestProof.openProof(of: request)
        #expect(model.requestProof.url != nil && model.requestProof.problem == nil)

        let employee = try await SignedIn(.employee)
        let mine = try await MyRequestsModel(context: employee.context(destinations: [.employee(.requests)]))
        await mine.load()
        let own = try #require(mine.services.value?.first)
        let access = mine.proofAccess(own)
        await mine.proof.openScopedProof(own.id, using: access, link: {
            await access.serviceProofLink(employee.scope, id: own.id, filename: own.proofName ?? "proof")
        }, stillCurrent: { mine.canOpenProof(own) })
        #expect(mine.proof.url != nil)
    }

    @Test func theWebsitesLinksOpenTheRightPage() {
        let open: (String) -> HRLinkTarget = { link in
            HRLinks.target(for: link, features: []) { _ in true }
        }
        #expect(open("/people?tab=requests") == .page(.management(.requests)))
        #expect(open("/people") == .page(.management(.people)))
        #expect(open("/requests/payroll/1") == .nothing)
        #expect(HRLinks.target(for: "/requests?request=x", features: []) { $0 == .employee(.requests) }
            == .page(.employee(.requests)))
    }
}
