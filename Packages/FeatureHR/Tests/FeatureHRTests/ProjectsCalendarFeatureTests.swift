import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Projects and calendar")
struct ProjectsCalendarFeatureTests {
    private let features: Set<HRServerFeature> = [.projects, .calendar, .people]

    private func owner() async throws -> (SignedIn, HRFeatureContext) {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await signedIn.context(features: features, destinations: [.management(.people)])
        return (signedIn, context)
    }

    @Test func projectsFilterByStatusAndShowNamedMembers() async throws {
        let (_, context) = try await owner()
        let model = ProjectsModel(context: context)
        await model.load()
        #expect(model.rows.count == 3 && model.list.value?.canManage == true)
        model.filter = .onHold
        await model.load()
        #expect(model.rows.map(\.name) == ["Sample hiring drive"])

        model.filter = nil
        await model.load()
        let first = try #require(model.rows.first)
        let detail = ProjectDetailModel(context: context, id: first.id, listChanged: model.load)
        await detail.load()
        let member = try #require(detail.detail.value?.members.first)
        #expect(detail.names[member.employeeID] == "Mona Sample")
    }

    @Test func aPersonIsPutOnAProjectOnceAndTakenOffIt() async throws {
        let (signedIn, context) = try await owner()
        let model = ProjectsModel(context: context)
        await model.load()
        let first = try #require(model.rows.first)
        let detail = ProjectDetailModel(context: context, id: first.id, listChanged: model.load)
        await detail.load()
        let form = detail.memberForm()
        let seeded = try #require(detail.detail.value?.members.first)
        #expect(!form.choices.contains { $0.id == seeded.employeeID })
        #expect(!form.canSave)
        form.employeeID = try #require(form.choices.first).id
        form.role = String(repeating: "a", count: 81)
        #expect(!form.canSave && form.isRoleTooLong)
        form.role = " Driver "
        await signedIn.server.failNext("/members", .answerLost)
        #expect(await !form.save())
        #expect(form.write.unconfirmedDraft != nil)
        await form.write.retry()
        #expect(await form.finished())
        #expect(detail.detail.value?.members.map(\.role) == ["Sample coordinator", "Driver"])

        await detail.remove(seeded)
        #expect(detail.removal.isSaved)
        #expect(detail.detail.value?.members.map(\.role) == ["Driver"])
    }

    @Test func aProjectIsAddedCheckedAndArchivedAgainstItsVersion() async throws {
        let (signedIn, context) = try await owner()
        let model = ProjectsModel(context: context)
        await model.load()
        let form = ProjectFormModel(context: context, project: nil, reload: model.load)
        form.name = "Sample audit"
        form.hasStart = true
        form.hasDue = true
        form.due = form.start.addingTimeInterval(-3 * 86400)
        #expect(await !form.save())
        #expect(form.errorKey == "error.dates")
        form.hasDue = false
        #expect(await form.save())
        let added = try #require(model.rows.first { $0.name == "Sample audit" })
        #expect(added.startDay != nil && added.dueDay == nil)

        let detail = ProjectDetailModel(context: context, id: added.id, listChanged: model.load)
        await detail.load()
        let changed = ProjectFields(name: "Renamed", status: .active, startDay: nil, dueDay: nil)
        _ = try await signedIn.api.updateProject(signedIn.scope, id: added.id, stamp: added.stamp, changed).get()
        await detail.archive()
        #expect(!detail.isArchived && detail.write.problem?.kind == .conflict)
        #expect(detail.detail.value?.project.name == "Renamed")
        await detail.setStatus(.done)
        #expect(detail.detail.value?.project.status == .done)
        await detail.archive()
        #expect(detail.isArchived)
        #expect(!model.rows.contains { $0.id == added.id })
    }

    @Test func theCalendarNarrowsToOneStatus() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let calendar = try await CalendarModel(context: owner.context(features: features))
        calendar.status = .cancelled
        await calendar.load()
        #expect(calendar.range.value?.events.isEmpty == true)

        calendar.status = .booked
        await calendar.load()
        let meeting = try #require(calendar.range.value?.events.first { $0.applicationID == nil })
        let edit = calendar.form(meeting)
        edit.status = .completed
        #expect(await edit.save())
        #expect(calendar.status == nil, "the saved event stays on screen")
        #expect(calendar.event(meeting.id)?.status == .completed)

        calendar.status = .completed
        await calendar.load()
        #expect(calendar.range.value?.events.map(\.id) == [meeting.id])
    }

    @Test func savedProjectDatesAndAnEventPlaceCanBeRemoved() async throws {
        let (signedIn, context) = try await owner()
        let model = ProjectsModel(context: context)
        await model.load()
        let project = try #require(model.rows.first { $0.startDay != nil && $0.dueDay != nil })
        let form = ProjectFormModel(context: context, project: project, reload: model.load)
        form.hasStart = false
        form.hasDue = false
        #expect(await form.save())
        let cleared = try #require(model.rows.first { $0.id == project.id })
        #expect(cleared.startDay == nil && cleared.dueDay == nil && cleared.name == project.name)

        let calendar = CalendarModel(context: context)
        await calendar.load()
        let meeting = try #require(calendar.range.value?.events.first { $0.applicationID == nil })
        let edit = calendar.form(meeting)
        edit.place = "Sample room"
        #expect(await edit.save())
        let placed = try #require(calendar.event(meeting.id))
        #expect(placed.place == "Sample room")
        let again = calendar.form(placed)
        again.place = " "
        #expect(await again.save())
        #expect(calendar.event(meeting.id)?.place == nil)
        #expect(await signedIn.server.writeKeys.count == 3)
    }

    @Test func theCalendarGroupsByDayAndMovesByWeekAndMonth() async throws {
        let (_, context) = try await owner()
        let model = CalendarModel(context: context)
        await model.load()
        #expect(model.days.map(\.day) == [WorkplaceTime.day(of: Date())])
        let interview = try #require(model.range.value?.events.first { $0.applicationID != nil })
        let meeting = try #require(model.range.value?.events.first { $0.applicationID == nil })
        #expect(!model.canChange(interview) && model.canChange(meeting))

        model.period.span = .month
        model.period = model.period.moved(by: 2)
        await model.load()
        #expect(model.event(meeting.id) == nil)
        model.showToday()
        await model.load()
        #expect(model.event(meeting.id) != nil)
    }

    @Test func anEventIsSavedOnceAndDeleted() async throws {
        let (signedIn, context) = try await owner()
        let model = CalendarModel(context: context)
        await model.load()
        let form = model.form(nil)
        #expect(WorkplaceTime.clock(of: form.start) == "10:00")
        form.title = "Sample review"
        form.end = form.start
        #expect(await !form.save())
        #expect(form.errorKey == "error.end")
        form.end = form.start.addingTimeInterval(1800)
        await signedIn.server.failNext("/v1/calendar/events", .answerLost)
        #expect(await !form.save())
        #expect(form.write.phase == .unconfirmed)
        #expect(await signedIn.server.requests.count { $0 == "POST /v1/calendar/events" } == 1)
        let saved = try #require(model.range.value?.events.first { $0.title == "Sample review" })
        #expect(saved.start == form.start)

        // A read can show the event, but the original create still owns the uncertain write.
        let firstKeys = await signedIn.server.writeKeys
        #expect(firstKeys.count == 1)
        #expect(await !model.delete(saved))
        #expect(await signedIn.server.writeKeys == firstKeys)
        #expect(model.event(saved.id) == saved)
        #expect(form.write.canRetryReviewed)
        await form.write.retryReviewed()
        #expect(form.write.phase == .idle && form.write.savedEarlier)
        let replayKeys = await signedIn.server.writeKeys
        #expect(replayKeys.count == 2 && Set(replayKeys).count == 1)
        #expect(replayKeys.first == firstKeys.first)
        #expect(await signedIn.server.requests.count { $0 == "POST /v1/calendar/events" } == 2)
        let matchingEvents = model.range.value?.events.filter { $0.title == "Sample review" }
        #expect(matchingEvents?.count == 1)
        let confirmed = try #require(model.event(saved.id))
        #expect(confirmed == saved)

        #expect(await model.delete(confirmed))
        #expect(model.event(saved.id) == nil)
        let deletePath = "DELETE /v1/calendar/events/\(saved.id.uuidString.lowercased())"
        #expect(await signedIn.server.requests.count { $0 == deletePath } == 1)
        let finalKeys = await signedIn.server.writeKeys
        #expect(finalKeys.count == 3 && Array(finalKeys.prefix(2)) == replayKeys && finalKeys.last != replayKeys.last)
    }
}
