import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Deciding requests")
struct ApprovalsModelTests {
    @Test func aConfirmedDecisionRemovesTheRowAndRefreshesTheCounts() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let before = model.count(nil)
        let id = try setup.id("LV-B2E4D1")
        await model.decide(id, .approve)
        #expect(model.item(id) == nil)
        #expect(model.count(nil) == before - 1)
        #expect(model.notice == .decided(id, .approve))
        #expect(model.payrollMonths.count == 1, "the paid month stays on screen")
        #expect(await setup.server.requests.last == "GET /v1/approvals")
    }

    @Test func aLostAnswerStaysVisibleAndIsCheckedWithTheSameKey() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let id = try setup.id("LV-A1F3C2")
        await setup.server.failNext("/decision", .answerLost)
        await model.decide(id, .approve)
        #expect(model.notice == nil, "no success without a receipt")
        #expect(model.unconfirmed.map(\.id) == [id])

        await model.decide(id, .reject, note: "Changed my mind")
        await model.reload()
        #expect(model.load.value?.contains { $0.id == id } == false, "the server did save it")
        #expect(model.unconfirmed.map(\.id) == [id], "it is kept until it is checked")
        #expect(await setup.server.writeKeys.count == 1)

        await model.writes[id]?.retry()
        let keys = await setup.server.writeKeys
        #expect(keys.count == 2)
        #expect(keys.first == keys.last)
        #expect(model.unconfirmed.isEmpty)
        #expect(model.notice == .decided(id, .approve))

        let team = try await ApprovalsSetup.open(.owner, .teamLeave, server: setup.server)
        #expect(team.model.item(id).map(\.canDecide) == false)
    }

    @Test func aDoubleTapSendsOneDecision() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let id = try setup.id("REQ-1A2B3C")
        async let first: Void = model.decide(id, .approve)
        async let second: Void = model.decide(id, .approve)
        _ = await (first, second)
        #expect(await setup.server.writeKeys.count == 1)
        #expect(model.notice == .decided(id, .approve))
    }

    @Test func losingAccessClearsTheOpenInbox() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let id = try setup.id("LV-A1F3C2")
        await setup.server.failNext("/decision", .offline)
        await model.decide(id, .approve)
        #expect(!model.unconfirmed.isEmpty)

        await setup.server.setReach("leaves", "none", for: .owner)
        await setup.server.setReach("fingerprint", "none", for: .owner)
        await model.reload()
        #expect(model.load.value == nil)
        #expect(model.load.problem?.kind == .denied)
        #expect(model.unconfirmed.isEmpty)
        #expect(model.item(id) == nil)
        #expect(setup.reported == [.denied])
    }

    @Test func aRequestSomeoneElseDecidedIsReloadedAndSaid() async throws {
        let owner = try await ApprovalsSetup.open(.owner)
        let office = try await ApprovalsSetup.open(.office, server: owner.server)
        let id = try owner.id("LV-A1F3C2")
        await office.model.decide(id, .reject, note: "Busy week")
        await owner.model.decide(id, .approve)
        #expect(owner.model.item(id) == nil)
        #expect(owner.model.notice == .gone(id, "This request was already decided."))
    }

    @Test func aRefusalKeepsTheRowWithItsReason() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let id = try setup.id("LV-C3D5E2")
        await model.decide(id, .approve)
        #expect(model.item(id) != nil)
        #expect(model.writes[id]?.problem?.message == "The employee does not have enough days left for this leave.")
    }

    @Test func nothingIsSentWithoutTheRightOrAUsableReason() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        let witness = try setup.id("REQ-2B3C4D")
        await model.decide(witness, .approve)
        await model.decide(witness, .reject, note: "   ")
        await model.decide(witness, .reject, note: String(repeating: "a", count: 501))
        let team = try await ApprovalsSetup.open(.owner, .teamLeave, server: setup.server)
        let decided = try team.id("LV-F6A8B5")
        await team.model.decide(decided, .approve)
        #expect(await setup.server.writeKeys.isEmpty)
        await model.decide(witness, .reject, note: "Another reason")
        #expect(model.notice == .decided(witness, .reject))
    }

    @Test func filtersAndSearchNarrowTheRowsAndTeamStatusAsksAgain() async throws {
        let setup = try await ApprovalsSetup.open(.owner)
        let model = setup.model
        model.kind = .attendance
        #expect(model.rows.count == model.count(.attendance))
        model.kind = nil
        model.query = "lv-a1f"
        #expect(model.rows.map(\.number) == ["LV-A1F3C2"])
        model.query = "nour"
        #expect(model.rows.count == 2)

        let team = try await ApprovalsSetup.open(.owner, .teamLeave, server: setup.server)
        team.model.status = .moreInfo
        await team.model.reload(fresh: true)
        #expect(team.model.rows.map(\.number) == ["LV-A79996"])
        #expect(team.model.rows.first?.canDecide == false)
    }

    @Test func theHomeLinksFollowTheServersPermissions() {
        let groups = ManagementLinks.groups([
            .management(.home), .management(.requests), .management(.people), .management(.profile),
        ])
        #expect(groups.map(\.pages) == [[.people], [.profile]])
        for page in ManagementSpaceDestination.allCases {
            let key = ManagementLinks.titleKey(page)
            #expect(FiveLocalization.text(key, language: .arabic) != key)
        }
    }

    @Test func bothLanguagesHaveEveryString() throws {
        // Found by walking up, so it works from the package folder and from a combined checkout.
        let tail = "Sources/DesignSystem/Resources/Approvals.xcstrings"
        var root = URL(fileURLWithPath: #filePath)
        var found: URL?
        while found == nil, root.pathComponents.count > 1 {
            root.deleteLastPathComponent()
            found = [tail, "DesignSystem/" + tail].map { root.appendingPathComponent($0) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        let file = try #require(found)
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        #expect(strings.count > 90)
        for key in strings.keys {
            for language in FiveAppLanguage.allCases {
                let value = FiveFeatureLocalization.text(key, language: language, table: "Approvals")
                #expect(value != key && !value.isEmpty, "\(key) \(language.rawValue)")
            }
            let english = FiveFeatureLocalization.text(key, language: .english, table: "Approvals")
            let arabic = FiveFeatureLocalization.text(key, language: .arabic, table: "Approvals")
            #expect(english != arabic, "\(key) is not translated")
        }
    }
}
