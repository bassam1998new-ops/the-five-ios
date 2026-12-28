@testable import CoreNetwork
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

    @Test func anExplicitlyRefusedPendingRowCannotReplayAnOriginalDecision() async throws {
        let server = PreviewServer()
        let model = try await inbox(server)
        guard case let .details(details) = try item(model, .details),
              case let .service(service) = try item(model, .service)
        else {
            Issue.record("The synthetic pending request rows are missing")
            return
        }
        // The current inbox filters these out. A supplied explicit denial must still fail closed.
        let denied: [ApprovalItem] = [
            .details(.init(
                id: details.id, field: details.field, value: details.value, reason: details.reason,
                status: .pending, note: details.note, sentAt: details.sentAt, employeeName: details.employeeName,
                canCancel: details.canCancel, canDecide: false
            )),
            .service(.init(
                id: service.id, detail: service.detail, status: .pending, startDay: service.startDay,
                endDay: service.endDay, amountEGP: service.amountEGP, reason: service.reason,
                note: service.note, proofName: service.proofName, sentAt: service.sentAt,
                employeeName: service.employeeName, canCancel: service.canCancel, canDecide: false
            )),
        ]
        for row in denied {
            let original: Result<Bool, APIProblem> = await model.intents.run(
                row.id, intent: .decision(.init(verdict: .reject, note: "Synthetic reason")),
                proposedKey: UUID(), canStart: true
            ) { _, _ in .failure(APIProblem(.outcomeUnknown)) }
            #expect(original == .failure(APIProblem(.outcomeUnknown)))
        }
        model.load.replace(denied)
        for row in denied {
            #expect(!model.canRecoverOriginal(row.id) && !model.recoverable.contains(row.id))
            await model.recover(row.id)
        }
        #expect(await server.writeKeys.isEmpty)
        #expect(model.intents.uncertainIDs.count == 2)
        model.load.replace([])
        // An omitted row remains eligible only for checking its original exact key.
        #expect(denied.allSatisfy { model.recoverable.contains($0.id) })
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

    @Test func reloadingTheSameServiceRowRetiresOnlyItsPrivateProofCopy() async throws {
        let model = try await inbox()
        let row = try item(model, .service)
        guard case let .service(request) = row else {
            Issue.record("Missing synthetic service request")
            return
        }
        let access = model.api.managementAdmitted { model.currentItem(row.id) == row }
        await model.requestProof.openScopedProof(
            request.id, using: access,
            link: { await access.serviceProofLink(model.scope, id: request.id, filename: request.proofName ?? "proof")
            },
            stillCurrent: { model.currentItem(row.id) == row }
        )
        let privateCopy = try #require(model.requestProof.url)
        let unrelated = RemoteFilePreview(api: model.api, scope: model.scope, report: { _ in })
        await unrelated.openProof(of: request)
        let otherCopy = try #require(unrelated.url)
        #expect(privateCopy != otherCopy)
        await model.reload()
        #expect(model.currentItem(row.id) == row)
        #expect(model.requestProof.url == nil && !FileManager.default.fileExists(atPath: privateCopy.path))
        #expect(unrelated.url == otherCopy && FileManager.default.fileExists(atPath: otherCopy.path))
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
