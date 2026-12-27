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

    @Test func aSavedSalaryAndDeadlineCanBeRemoved() async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let role = try #require(model.list.value?.roles.first { $0.title == "Sample Accountant" })
        let first = model.form(editing: role)
        first.hasDeadline = true
        first.deadline = Date().addingTimeInterval(30 * 86400)
        await first.save()
        let dated = try #require(model.list.value?.roles.first { $0.id == role.id })
        #expect(dated.deadline != nil && dated.salaryMin != nil)

        let form = model.form(editing: dated)
        form.salaryMin = ""
        form.hasDeadline = false
        #expect(form.errors.isEmpty && form.changes.removed == [.salaryMin, .deadline])
        await setup.server.failNext("/v1/hiring/roles", .answerLost)
        await form.save()
        #expect(form.update.phase == .found(true) || form.isSaved, "the check sees the values are gone")
        await model.reload()
        let saved = try #require(model.list.value?.roles.first { $0.id == role.id })
        #expect(saved.salaryMin == nil && saved.deadline == nil && saved.salaryMax == dated.salaryMax)
    }

    @Test func editingSendsOnlyWhatChangedAndRolesCloseAndArchive() async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let role = try #require(model.list.value?.roles.first { $0.title == "Sample Accountant" })
        let form = model.form(editing: role)
        #expect(!form.hasChanges)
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
        #expect(model.lastDone == nil, "no success without a receipt")
        #expect(model.actions[role.id]?.phase == .found(true))
        #expect(model.detail.value?.role.status == .archived)
        #expect(await setup.sent("POST", ending: "/archive") == 1)
    }

    @Test func aLostRoleChangeIsReadBackAndNotResent() async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let role = try #require(model.list.value?.roles.first { $0.title == "Sample Accountant" })
        await model.open(role.id)
        let form = model.form(editing: role)
        form.city = "Sample Town"
        await setup.server.failNext("/hiring/roles/", .offline)
        await form.save()
        #expect(form.update.phase == .found(false))
        #expect(form.canSave && !form.isSaved)

        // The fresh exact retry review must succeed before the simulated lost PATCH answer.
        await setup.server.failNext("/hiring/roles/", .answerLost, skipping: 1)
        await form.save()
        #expect(form.update.phase == .found(true))
        #expect(!form.canSave)
        #expect(model.detail.value?.role.city == "Sample Town")
        #expect(await setup.sent("PATCH", ending: role.id.uuidString.lowercased()) == 2)
        let editKeys = await setup.server.writeKeys
        #expect(editKeys.count == 2 && Set(editKeys).count == 1)

        await setup.server.failNext("/archive", .answerLost)
        await setup.server.failNext("/hiring/roles/", .offline)
        await model.perform(.archive, on: role.id)
        #expect(model.actions[role.id]?.phase == .unchecked)
        await model.perform(.archive, on: role.id)
        #expect(await setup.sent("POST", ending: "/archive") == 1)
        await model.actions[role.id]?.checkAgain()
        #expect(model.actions[role.id]?.phase == .found(true))
    }

    @Test(arguments: [false, true])
    func aChangedRoleNeverReceivesItsUnconfirmedEditOrArchiveAgain(archive: Bool) async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let role = try #require(model.rows.first { $0.status == .open })
        await model.open(role.id)
        let write: RepeatableWrite
        if archive {
            await setup.server.failNext("/archive", .offline)
            await model.perform(.archive, on: role.id)
            write = try #require(model.actions[role.id])
        } else {
            let form = model.form(editing: role)
            form.city = "Original unsent city"
            await setup.server.failNext("/hiring/roles/", .offline)
            await form.save()
            write = form.update
        }
        #expect(write.phase == .found(false) && write.intent != nil)

        var fields = HiringRoleFields()
        fields.city = "Newer sample city"
        let newer = try await setup.signedIn.api.updateHiringRole(setup.signedIn.scope, id: role.id, fields).get()
        let before = await setup.server.writeKeys
        await write.retryReviewed()
        #expect(await setup.server.writeKeys == before)
        #expect(write.phase == .unchecked && write.retryReviewBlocked && write.intent != nil)
        let current = try await setup.signedIn.api.hiringRole(setup.signedIn.scope, id: role.id).get()
        #expect(current.role == newer && current.role.city == "Newer sample city" && current.role.status == .open)
    }

    @Test func aLostRoleCreateIsSentOnceAndTheListReloads() async throws {
        let setup = try await HiringSetup.open()
        let model = RolesModel(context: setup.context)
        await model.reload()
        let form = model.form(editing: nil)
        form.title = "Sample Engineer"
        await setup.server.failNext("/hiring/roles", .answerLost)
        await form.save()
        #expect(form.creation.phase == .unconfirmed)
        #expect(!form.canSave && !form.isSaved)
        await form.save()
        #expect(await setup.sent("POST", ending: "/hiring/roles") == 1)
        #expect(await setup.sent("GET", ending: "/hiring/roles") == 2)
        #expect(model.rows.filter { $0.title == "Sample Engineer" }.count == 1)
        let reopened = model.form(editing: nil)
        #expect(reopened === form && !reopened.canSave, "reopening cannot discard an unanswered create")
        let before = await setup.server.writeKeys
        await reopened.creation.retryReviewed()
        #expect(reopened.creation.savedEarlier && !reopened.canSave)
        #expect(await setup.server.writeKeys.count == before.count + 1)
        #expect(await setup.server.writeKeys.last == before.last)
        #expect(model.rows.filter { $0.title == "Sample Engineer" }.count == 1)
        #expect(model.form(editing: nil).canSave, "only an explicit new form after recovery may start fresh")
    }

    @Test func aLostBookingIsSentOnceThenMovedAndCancelled() async throws {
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
        await form.save()
        #expect(form.creation.phase == .unconfirmed)
        #expect(await setup.sent("POST", ending: "/hiring/interviews") == 1)
        #expect(model.upcoming().count == before + 1, "the list was loaded again")

        let booked = try #require(model.upcoming().first { $0.candidateName == "Mona Sample" })
        let again = model.form(rescheduling: booked)
        again.startsAt = booked.startsAt?.addingTimeInterval(7200) ?? Date()
        await setup.server.failNext("/hiring/interviews/", .offline)
        await again.save()
        #expect(again.update?.write.unconfirmedDraft != nil && !again.canSave)
        await again.retryUpdate()
        #expect(again.isSaved && again.update?.notice == .confirmed)
        #expect(model.interview(booked.id)?.startsAt == again.startsAt)
        let moved = try #require(model.interview(booked.id))
        await model.change(ApplicationInterviewDraft(moved, change: .cancel))
        #expect(model.interview(booked.id)?.status == .cancelled)
        #expect(model.past().contains { $0.id == booked.id })
        #expect(await setup.sent("PATCH", ending: booked.id.uuidString.lowercased()) == 3)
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

        model.startNew()
        model.label = "Sample second"
        await setup.server.failNext("/hiring/links", .answerLost)
        await model.save()
        await model.save()
        #expect(model.created == nil && model.write.phase == .unconfirmed)
        #expect(await setup.sent("POST", ending: "/hiring/links") == 2)
        #expect(model.rows.filter { $0.label == "Sample second" }.count == 1)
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
