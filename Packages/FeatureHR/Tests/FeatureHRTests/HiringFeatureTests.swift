import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

@MainActor
private struct HiringSetup {
    let signedIn: SignedIn
    let context: HRFeatureContext
    let reported: Reported

    final class Reported {
        var kinds: [APIProblem.Kind] = []
    }

    static func open(_ person: PreviewPerson = .owner, server: PreviewServer? = nil) async throws -> HiringSetup {
        let signedIn = try await SignedIn(person, server: server ?? PreviewServer(enabling: ["hiring"]))
        let reported = Reported()
        let context = try await signedIn.context(features: ["hiring"], report: { reported.kinds.append($0.kind) })
        return HiringSetup(signedIn: signedIn, context: context, reported: reported)
    }

    var server: PreviewServer {
        signedIn.server
    }

    func candidates() async -> CandidatesModel {
        let model = CandidatesModel(context: context)
        await model.reload()
        await model.loadStages()
        return model
    }

    func stageMoves() async -> Int {
        await server.requests.filter { $0.hasPrefix("POST") && $0.hasSuffix("/stage") }.count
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
    @Test func aLostAnswerIsCheckedWithTheSameKeyAndMovesOnce() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        let change = try move(model, from: .screen, to: .interview)
        await setup.server.failNext("/stage", .answerLost)
        await model.move(change)
        #expect(model.notice == nil, "no success without a receipt")
        #expect(model.unconfirmedMoves == [change])

        await model.move(HiringStageMove(
            candidateID: change.candidateID, applicationID: change.applicationID, from: .screen, to: .lost,
            reason: nil
        ))
        #expect(await setup.stageMoves() == 1, "nothing else is sent until it is checked")

        await model.writes[change.applicationID]?.retry()
        let keys = await setup.server.writeKeys
        #expect(keys.count == 2 && keys.first == keys.last)
        #expect(model.unconfirmedMoves.isEmpty)
        #expect(model.notice == .moved("Nour Example", from: .screen, to: .interview))
        #expect(model.entries(.interview).count == 1)
        #expect(model.entries(.screen).isEmpty)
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
        #expect(model.unconfirmedMoves.isEmpty)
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
        #expect(model.rows.map(\.name) == ["Nour Example"])
    }

    @Test func losingAccessClearsEveryPersonalValue() async throws {
        let setup = try await HiringSetup.open()
        let model = await setup.candidates()
        let id = try #require(model.entries(.screen).first?.candidate.id)
        await model.open(id)
        await setup.server.failNext("/stage", .offline)
        try await model.move(move(model, from: .screen, to: .offer))
        #expect(!model.unconfirmedMoves.isEmpty && model.detail.value != nil)

        await setup.server.setReach("candidates", "none", for: .owner)
        await setup.server.setReach("pipeline", "none", for: .owner)
        await model.reload()
        #expect(model.list.value == nil && model.detail.value == nil)
        #expect(model.applications.isEmpty && model.unconfirmedMoves.isEmpty)
        #expect(model.interviews.list.value == nil && model.roles.value == nil)
        #expect(model.list.problem?.kind == .denied)
        #expect(setup.reported.kinds == [.denied])
    }
}

@MainActor
@Suite("Hiring forms")
struct HiringFormTests {
    @Test func aRoleNeedsATitleAndAnOrderedSalary() async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let form = model.form(editing: nil)
        form.salaryMin = "٩٠٠٠"
        form.salaryMax = "8,000"
        form.vacancies = "0"
        await form.save()
        #expect(form.error(.title) == "form.error.title")
        #expect(form.error(.salaryMax) == "form.error.salaryOrder")
        #expect(form.error(.vacancies) == "form.error.vacancies")
        #expect(await setup.server.writeKeys.isEmpty)

        form.title = "Sample Engineer"
        form.salaryMax = "12000"
        form.vacancies = "٣"
        form.skills = "Swift، Sample, "
        await form.save()
        let saved = try #require(model.list.value?.roles.first { $0.title == "Sample Engineer" })
        #expect(saved.salaryMin == 9000 && saved.vacancies == 3 && saved.skills == ["Swift", "Sample"])
    }

    @Test func editingSendsOnlyWhatChangedAndRolesCloseAndArchive() async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let role = try #require(model.list.value?.roles.first { $0.title == "Sample Accountant" })
        let form = model.form(editing: role)
        #expect(!form.hasChanges)
        form.salaryMin = ""
        #expect(form.errors[.salaryMin] == "form.error.keepSalary")
        form.salaryMin = "18000"
        form.city = "Sample Town"
        var expected = HiringRoleFields()
        expected.city = "Sample Town"
        #expect(form.changes == expected)
        await form.save()

        await model.open(role.id)
        await model.perform(.markFilled, on: role.id)
        #expect(model.detail.value?.role.status == .placed)
        #expect(model.detail.value?.role.city == "Sample Town")
        await model.perform(.reopen, on: role.id)
        #expect(model.detail.value?.role.status == .open)
        await setup.server.failNext("/archive", .answerLost)
        await model.perform(.archive, on: role.id)
        #expect(model.lastDone == nil)
        await model.actions[role.id]?.retry()
        #expect(model.lastDone?.action == .archive)
        #expect(model.detail.value?.role.status == .archived)
    }

    @Test func aLostBookingIsKeptAndSavedOnceThenMovedAndCancelled() async throws {
        let setup = try await HiringSetup.open()
        let model = InterviewsModel(context: setup.context)
        await model.reload()
        let before = model.upcoming().count
        let form = model.form(for: .init())
        await form.save()
        #expect(form.error("name") == "interview.error.name")
        form.candidateName = "Mona Sample"
        form.place = "http://meet.example.invalid/x"
        await form.save()
        #expect(form.error("place") == "interview.error.secureLink")
        form.place = "https://meet.example.invalid/x"
        await setup.server.failNext("/hiring/interviews", .answerLost)
        await form.save()
        #expect(model.form(for: .init()) === form, "reopening the sheet shows the same booking")
        await form.write.retry()
        #expect(model.upcoming().count == before + 1)

        let booked = try #require(model.upcoming().first { $0.candidateName == "Mona Sample" })
        let again = model.form(rescheduling: booked)
        again.startsAt = booked.startsAt?.addingTimeInterval(7200) ?? Date()
        await again.save()
        #expect(model.interview(booked.id)?.startsAt == again.startsAt)
        await model.change(booked.id, .cancel)
        #expect(model.interview(booked.id)?.status == .cancelled)
        #expect(model.past().contains { $0.id == booked.id })
    }

    @Test func theChosenTimeZoneKeepsTheHourPicked() async throws {
        let setup = try await HiringSetup.open()
        let form = InterviewsModel(context: setup.context).form(for: .init())
        let start = form.startsAt
        let dubai = try #require(TimeZone(identifier: "Asia/Dubai"))
        form.zone = dubai
        let shift = dubai.secondsFromGMT(for: start) - WorkplaceTime.zone.secondsFromGMT(for: start)
        #expect(form.startsAt == start.addingTimeInterval(Double(-shift)))
    }

    @Test func aLinkIsCreatedForARole() async throws {
        let setup = try await HiringSetup.open()
        let model = HiringLinksModel(context: setup.context)
        await model.reload()
        model.startNew()
        await model.save()
        #expect(model.error("label") == "link.error.label")
        model.label = "Sample campaign"
        model.channel = "LinkedIn"
        await model.save()
        #expect(model.created?.channel == "LinkedIn")
        #expect(model.rows.contains { $0.label == "Sample campaign" })
    }

    @Test func bothLanguagesHaveEveryString() throws {
        let tail = "Sources/DesignSystem/Resources/Hiring.xcstrings"
        var root = URL(fileURLWithPath: #filePath)
        var found: URL?
        while found == nil, root.pathComponents.count > 1 {
            root.deleteLastPathComponent()
            found = [tail, "DesignSystem/" + tail].map { root.appendingPathComponent($0) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: #require(found))) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        // Patterns and brand names read the same in both.
        let shared: Set = ["salary.range", "pipeline.stageCount", "channel.linkedin", "channel.facebook"]
        for key in strings.keys where !shared.contains(key) {
            let english = FiveFeatureLocalization.text(key, language: .english, table: "Hiring")
            let arabic = FiveFeatureLocalization.text(key, language: .arabic, table: "Hiring")
            #expect(english != key && arabic != key && english != arabic, "\(key) is not translated")
        }
        for stage in HiringStage.known {
            #expect(HiringCopy(language: .arabic).stage(stage) != "stage.\(stage.wireValue)")
        }
    }
}
