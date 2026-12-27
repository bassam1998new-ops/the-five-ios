import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct HiringSetup {
    let signedIn: SignedIn
    let context: HRFeatureContext
    let reported: Reported

    final class Reported {
        var kinds: [APIProblem.Kind] = []
    }

    static func open(_ person: PreviewPerson = .owner, server: PreviewServer? = nil) async throws -> HiringSetup {
        let signedIn = try await SignedIn(person, server: server ?? PreviewServer(enabling: ["hiring"]))
        let reported = Reported()
        let authority = try #require(await signedIn.session.authority(for: signedIn.scope))
        let intents = InterviewIntentStore(
            scope: signedIn.scope,
            authorityRevision: authority.revision,
            space: .management
        )
        let context = try await signedIn.context(
            features: [.hiring], destinations: [.management(.candidates), .management(.hiringPipeline)],
            space: .management, interviewIntentStore: intents, report: { reported.kinds.append($0.kind) }
        )
        return HiringSetup(signedIn: signedIn, context: context, reported: reported)
    }

    var server: PreviewServer {
        signedIn.server
    }

    func candidates() async -> CandidatesModel {
        let ids = (7201 ... 7204).compactMap {
            UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", $0))
        }
        let model = CandidatesModel(context: context, admission: .init(stageMoves: Set(ids)))
        await model.reload()
        await model.loadStages()
        return model
    }

    func stageMoves() async -> Int {
        await sent("POST", ending: "/stage")
    }

    func sent(_ method: String, ending: String) async -> Int {
        await server.requests.filter { $0.hasPrefix(method + " ") && $0.hasSuffix(ending) }.count
    }
}

@MainActor
private func move(_ model: CandidatesModel, from: HiringStage, to: HiringStage) throws -> HiringStageMove {
    let entry = try #require(model.entries(from).first)
    return HiringStageMove(
        candidateID: entry.candidate.id, applicationID: entry.id, from: from, to: to, reason: nil
    )
}

@MainActor
@Suite("Hiring pipeline")
struct HiringPipelineTests {
    @Test func aLostStageMoveIsSettledByReadingThePersonAgain() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        let change = try move(model, from: .screen, to: .interview)
        await setup.server.failNext("/stage", .answerLost)
        await model.move(change)
        #expect(model.notice == .found("Nour Example", .interview))
        #expect(await setup.stageMoves() == 1)
        #expect(await setup.server.writeKeys.count == 1)
        #expect(model.uncheckedMoves.isEmpty)
        #expect(model.entries(.interview).count == 1)
        #expect(model.entries(.screen).isEmpty)
    }

    @Test func aMoveThatNeverArrivedIsSaidToBeMissing() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        await setup.server.failNext("/stage", .offline)
        try await model.move(move(model, from: .screen, to: .offer))
        #expect(model.notice == .notFound("Nour Example", still: .screen))
        #expect(await setup.stageMoves() == 1)
        #expect(model.entries(.screen).count == 1)
    }

    @Test func aMoveThatCannotBeCheckedHoldsUntilItIs() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        let change = try move(model, from: .screen, to: .interview)
        await setup.server.failNext("/stage", .answerLost)
        // The read just before sending gets through; the one after it does not.
        await setup.server.failNext("/candidates/\(change.candidateID.uuidString.lowercased())", .offline, skipping: 1)
        await model.move(change)
        #expect(model.notice == nil)
        #expect(model.uncheckedMoves == [change])

        await model.move(HiringStageMove(
            candidateID: change.candidateID, applicationID: change.applicationID, from: .screen, to: .lost,
            reason: nil
        ))
        #expect(await setup.stageMoves() == 1, "nothing else is sent until it is checked")

        await model.check(change.applicationID)
        #expect(model.notice == .found("Nour Example", .interview))
        #expect(model.uncheckedMoves.isEmpty)
        #expect(await setup.stageMoves() == 1)
    }

    @Test func aStaleMoveSendsNothingAndSaysWhereThePersonIs() async throws {
        let owner = try await HiringSetup.open()
        let office = try await HiringSetup.open(.office, server: owner.server)
        let first = await owner.candidates()
        let second = await office.candidates()
        let late = try move(first, from: .screen, to: .lost)
        try await second.move(move(second, from: .screen, to: .offer))
        await first.move(late)
        #expect(await owner.stageMoves() == 1)
        #expect(first.notice == .stale("Nour Example", now: .offer))
        #expect(first.entries(.offer).count == 1)
    }

    @Test func aRefusedMoveReloadsAndKeepsTheStage() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        await setup.server.failNext("/stage", .refused(status: 409, code: "conflict"))
        try await model.move(move(model, from: .screen, to: .offer))
        #expect(model.notice == .notSent("The sample server refused this."))
        #expect(model.entries(.screen).count == 1)
        #expect(model.uncheckedMoves.isEmpty)
    }

    @Test func countsAreHiddenWhenOnePersonCannotBeRead() async throws {
        let setup = try await HiringSetup.open()
        let model = CandidatesModel(context: setup.context)
        await model.reload()
        await setup.server.failNext("/candidates/", .offline)
        await model.loadStages()
        #expect(!model.hasStages)
        #expect(model.indexProblem?.kind == .unreachable)
        await model.loadStages()
        #expect(model.hasStages)
        model.stageFilter = .screen
        await model.reload()
        #expect(model.rows.map(\.name) == ["Nour Example"])
    }

    @Test func losingAccessClearsEveryPersonalValue() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        let id = try #require(model.entries(.screen).first?.candidate.id)
        await model.open(id)
        let change = try move(model, from: .screen, to: .offer)
        await setup.server.failNext("/stage", .offline)
        await setup.server.failNext("/candidates/\(id.uuidString.lowercased())", .offline, skipping: 1)
        await model.move(change)
        #expect(!model.uncheckedMoves.isEmpty && model.detail.value != nil)

        await setup.server.setReach("candidates", "none", for: .owner)
        await setup.server.setReach("pipeline", "none", for: .owner)
        await model.reload()
        #expect(model.list.value == nil && model.detail.value == nil)
        #expect(model.applications.isEmpty && model.uncheckedMoves.isEmpty)
        #expect(model.interviews.list.value == nil && model.roles.value == nil)
        #expect(model.list.problem?.kind == .denied)
        #expect(setup.reported.kinds == [.denied])
    }
}
