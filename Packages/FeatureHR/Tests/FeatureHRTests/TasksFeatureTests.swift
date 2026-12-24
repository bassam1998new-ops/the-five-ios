import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Tasks")
struct TasksFeatureTests {
    private func model(
        _ person: PreviewPerson, server: PreviewServer = PreviewServer(enabling: ["tasks"])
    ) async throws -> (SignedIn, TasksModel) {
        let signedIn = try await SignedIn(person, server: server)
        let model = try await TasksModel(context: signedIn.context(features: ["tasks"]))
        await model.load()
        return (signedIn, model)
    }

    private func titles(_ model: TasksModel) -> [String] {
        model.sections.flatMap(\.tasks).map(\.title)
    }

    @Test func myDayHoldsOnlyWhatIsDueAndOwnTasksComeFirst() async throws {
        let (owner, model) = try await model(.owner)
        #expect(model.sections.map(\.group) == [.overdue, .today])
        model.view = .open
        #expect(model.sections.map(\.group) == [.overdue, .today, .upcoming])
        #expect(model.hasOthers)
        model.mineOnly = false
        #expect(model.sections.map(\.group).contains(.nodate))
        model.view = .done
        await model.load()
        #expect(titles(model) == ["Sample finished task"])

        let (_, lead) = try await self.model(.lead, server: owner.server)
        lead.view = .open
        #expect(titles(lead) == ["Review the sample rota"])
    }

    @Test func aStaleChangeLoadsTheNewerTaskAndSaysSo() async throws {
        let (owner, model) = try await model(.owner)
        let task = try #require(model.sections.first?.tasks.first)
        let newer = TaskFields(title: "Renamed", notes: "", priority: .high, dueDay: task.dueDay, dueTime: "09:30")
        _ = try await owner.api.updateTask(owner.scope, id: task.id, version: task.version, newer).get()
        await model.toggle(task)
        #expect(model.write.problem?.kind == .conflict)
        #expect(model.sections.first?.tasks.first?.title == "Renamed")
        #expect(model.sections.first?.tasks.first?.dueTime == "09:30")
    }

    @Test func aLostAnswerIsNeverSentAgain() async throws {
        let (owner, model) = try await model(.owner)
        let form = TaskFormModel(context: model.context, task: nil, reload: model.load)
        #expect(await !form.save())
        #expect(form.errorKey == "error.title")
        form.title = "  Order sample chairs "
        form.hasDue = true
        await owner.server.failNext("/v1/tasks", .answerLost)
        #expect(await !form.save())
        #expect(form.write.phase == .unconfirmed && form.write.isLocked)
        #expect(await owner.server.requests.count { $0 == "POST /v1/tasks" } == 1)
        #expect(titles(model).count { $0 == "Order sample chairs" } == 1, "the reload shows what was saved")
    }

    @Test func aDeadlineInAnotherZoneDoesNotMoveWhenTheTaskIsEdited() async throws {
        let (owner, model) = try await model(.owner)
        let first = try #require(model.sections.first?.tasks.first)
        let elsewhere = TaskFields(
            title: first.title, notes: "", priority: .high, dueDay: first.dueDay, dueTime: "09:30",
            dueZone: "Asia/Tokyo"
        )
        _ = try await owner.api.updateTask(owner.scope, id: first.id, version: first.version, elsewhere).get()
        await model.load()
        let task = try #require(model.sections.flatMap(\.tasks).first { $0.id == first.id })
        let form = TaskFormModel(context: model.context, task: task, reload: model.load)
        #expect(form.zone.identifier == "Asia/Tokyo")
        form.title = "Sample renamed"
        #expect(form.fields?.dueTime == "09:30" && form.fields?.dueDay == first.dueDay)
        #expect(await form.save())
        let saved = try #require(model.sections.flatMap(\.tasks).first { $0.id == first.id })
        #expect(saved.dueZone == "Asia/Tokyo" && saved.dueTime == "09:30" && saved.dueDay == first.dueDay)
    }

    @Test func aDeadlineAndItsDescriptionCanBeRemoved() async throws {
        let (_, model) = try await model(.owner)
        let task = try #require(model.sections.first?.tasks.first)
        let timed = TaskFormModel(context: model.context, task: task, reload: model.load)
        timed.notes = "Sample description"
        timed.hasTime = true
        #expect(await timed.save())
        let withTime = try #require(model.sections.flatMap(\.tasks).first { $0.id == task.id })
        #expect(withTime.dueTime != nil && withTime.notes != nil)

        let form = TaskFormModel(context: model.context, task: withTime, reload: model.load)
        form.notes = ""
        form.hasDue = false
        #expect(await form.save())
        model.view = .open
        let saved = try #require(model.sections.flatMap(\.tasks).first { $0.id == task.id })
        #expect(saved.notes == nil && saved.dueDay == nil && saved.dueTime == nil && saved.dueZone == nil)
    }

    @Test func editingKeepsASavedDateAndArchivingRemovesTheTask() async throws {
        let (_, model) = try await model(.owner)
        let task = try #require(model.sections.first?.tasks.first)
        let form = TaskFormModel(context: model.context, task: task, reload: model.load)
        #expect(form.fields?.dueDay == task.dueDay)
        form.notes = "Bring the sample folder"
        #expect(await form.save())
        let saved = try #require(model.sections.first?.tasks.first)
        #expect(saved.notes == "Bring the sample folder" && saved.version == task.version + 1)
        await model.archive(saved)
        #expect(!titles(model).contains(saved.title))
    }

    @Test func someoneWithoutTasksIsRefused() async throws {
        var reported: [APIProblem.Kind] = []
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: ["tasks"]))
        let model = try await TasksModel(context: employee.context(report: { reported.append($0.kind) }))
        await model.load()
        #expect(model.list.value == nil && model.list.problem?.kind == .denied)
        #expect(reported == [.denied])
    }
}
