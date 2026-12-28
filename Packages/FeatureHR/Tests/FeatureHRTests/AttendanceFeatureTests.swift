import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Own attendance and corrections")
struct MyAttendanceTests {
    /// 22:30 UTC on 9 March is already 10 March at the workplace.
    private let lateEvening = Date(timeIntervalSince1970: 1_773_095_400)

    @Test func daysAndTimesAreReadAtTheWorkplaceAndNeverInTheFuture() async throws {
        let employee = try await SignedIn(.employee)
        let now = lateEvening
        let model = try await MyAttendanceModel(context: employee.context(destinations: [.employee(.attendance)])) {
            now
        }
        #expect(model.today == "2026-03-10")
        model.reason = "  Reader was off  "
        model.time = now
        model.day = now
        #expect(model.request == CorrectionRequest(
            day: "2026-03-10", kind: .checkIn, time: "00:30", reason: "Reader was off"
        ))
        model.day = now.addingTimeInterval(86400)
        #expect(model.request == nil, "a future day is refused")
        model.day = now
        model.reason = "no"
        #expect(model.request == nil)
        await model.send()
        #expect(model.showsInvalid)
        #expect(await employee.server.writeKeys.isEmpty)
    }

    @Test func aLostAnswerIsCheckedWithTheSameKeyAndSavedOnce() async throws {
        let employee = try await SignedIn(.employee)
        let model = try await MyAttendanceModel(context: employee.context(destinations: [.employee(.attendance)]))
        await model.load()
        let before = try #require(model.corrections.value).count
        #expect(model.month.value == nil, "the month stays hidden without its feature")
        await employee.server.failNext("/attendance/corrections", .answerLost)
        model.reason = "Forgot my card"
        await model.send()
        #expect(model.write.unconfirmedDraft != nil)
        await model.write.retry()
        #expect(model.write.isSaved)
        await model.confirmed()
        let keys = await employee.server.writeKeys
        #expect(keys.count == 2 && keys[0] == keys[1])
        #expect(model.corrections.value?.count == before + 1)
        #expect(model.corrections.value?.first?.status == .pending)
        let requests = await employee.server.requests
        #expect(!requests.contains { $0.hasSuffix("/attendance/me") })
    }

    @Test func someoneWithoutARecordIsRefusedByTheServer() async throws {
        let office = try await SignedIn(.office)
        let model = try await MyAttendanceModel(context: office.context(destinations: [.employee(.attendance)]))
        model.reason = "Forgot my card"
        await model.send()
        #expect(!model.write.isSaved && model.write.unconfirmedDraft == nil)
        #expect(await office.server.writeKeys.isEmpty)
        let refusal = await office.api.requestCorrection(office.scope, key: UUID(), CorrectionRequest(
            day: model.today, kind: .checkIn, time: "09:00", reason: "Forgot my card"
        ))
        guard case let .failure(problem) = refusal else { Issue.record("Expected canonical unlinked refusal"); return }
        #expect(problem.kind == .notFound)
    }

    @Test func theMonthAndDayLoadWhenTheServerOffersThem() async throws {
        let server = PreviewServer(enabling: ["attendance"])
        let employee = try await SignedIn(.employee, server: server)
        let model = try await MyAttendanceModel(context: employee.context(
            features: [.attendance],
            destinations: [.employee(.attendance)]
        ))
        await model.load()
        let month = try #require(model.month.value)
        #expect(month.month == model.shownMonth)
        #expect(!model.canGoForward)
        await model.moveMonth(-1)
        #expect(model.month.value?.month == model.shownMonth)
        let day = try #require(model.month.value?.days.first)
        await model.loadDay(day.day)
        #expect(model.dayDetail.value?.events.map(\.kind) == [.checkIn, .checkOut])
        #expect(try WorkplaceTime.clock(of: #require(model.dayDetail.value?.day.checkInAt)) == "09:10")
        #expect(model.canGoForward)
    }
}

@MainActor
@Suite("Team attendance and places")
struct AttendanceAdminTests {
    @Test func theDayShowsTheRealNumbersAndAPersonsMonth() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await TeamAttendanceModel(context: owner.context(features: [.attendanceTeam]))
        await model.load()
        #expect(model.sheet.value?.numbers?.onLeave == 1)
        #expect(model.rows.map(\.state) == [.present, .late, .onLeave])
        #expect(model.rows.first?.firstIn == "09:00" || model.rows.first?.firstIn == "10:00")
        model.filter = .onLeave
        #expect(model.rows.map(\.name) == ["Nour Sample"])
        model.filter = nil
        model.search = "karim"
        #expect(model.rows.map(\.state) == [.late])
        await model.move(1)
        #expect(!model.canGoForward)

        model.tab = .people
        model.search = ""
        await model.load()
        let person = try #require(model.people.first)
        let month = try await PersonMonthModel(
            context: owner.context(features: [.attendanceTeam]), person: person, month: model.thisMonth
        )
        await month.load()
        #expect(month.month.value?.workedMinutes == 935)
        #expect(month.month.value?.days.map(\.state) == [.present, .late, .absent])
        await month.move(1)
        #expect(month.shownMonth == model.thisMonth)
        await month.move(-1)
        #expect(month.month.value?.month == month.shownMonth)
    }

    @Test func aTeamLeadIsNotOfferedEveryonesAttendanceAndARefusalIsNotAFailure() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let lead = try await SignedIn(.lead, server: server)
        let context = try await lead.context(features: [.attendanceTeam])
        #expect(!context.can(.management(.attendance)))
        #expect(!context.can(.management(.workplaces)))
        var reported: [APIProblem.Kind] = []
        let model = try await TeamAttendanceModel(
            context: lead.context(features: [.attendanceTeam], report: { reported.append($0.kind) })
        )
        await model.load()
        #expect(model.sheet.value == nil)
        #expect(model.sheet.problem?.kind == .denied)
        #expect(reported == [.denied])
    }

    @Test func aPlaceIsValidatedAndSavedOnce() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await PlacesModel(context: owner.context(features: [.attendanceTeam]))
        await model.load()
        model.draft.name = "Sample Branch"
        model.draft.latitude = "91"
        model.draft.longitude = "31.2"
        model.draft.radius = "5"
        #expect(model.draft.invalidFields == [.latitude, .radius])
        await model.save()
        #expect(await server.writeKeys.isEmpty)
        model.draft.latitude = "Ãƒâ„¢Ã‚Â£Ãƒâ„¢Ã‚Â Ãƒâ„¢Ã‚Â«Ãƒâ„¢Ã‚Â Ãƒâ„¢Ã‚Â¥"
        model.draft.radius = "Ãƒâ€ºÃ‚Â²Ãƒâ€ºÃ‚Â°Ãƒâ€ºÃ‚Â°"
        #expect(model.draft.place?.latitude == 30.05)
        #expect(model.draft.place?.radiusMeters == 200)
        await server.failNext("/attendance/places", .answerLost)
        await model.save()
        #expect(model.write.unconfirmedDraft != nil)
        await model.write.retry()
        #expect(model.write.isSaved)
        await model.load()
        #expect(model.places.value?.filter { $0.name == "Sample Branch" }.count == 1)
    }

    private func open(_ name: String, server: PreviewServer) async throws -> PlaceChangeModel {
        let owner = try await SignedIn(.owner, server: server)
        let list = try await PlacesModel(context: owner.context(features: [.attendanceTeam]))
        await list.load()
        return try PlaceChangeModel(list: list, place: #require(list.places.value?.first { $0.name == name }))
    }

    @Test func aPlaceInUseIsNotDeletedAndSaysWhy() async throws {
        let model = try await open("Sample Office", server: PreviewServer(enabling: ["attendance_team"]))
        await model.delete()
        guard case let .refused(problem) = model.phase else { Issue.record("not refused"); return }
        #expect(problem.message == "This place is still in use, so it cannot be deleted.")
        #expect(!model.deleted)
        #expect(model.place != nil)
    }

    @Test func afterALostAnswerThePlacesAreReadAndNothingIsSentTwice() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let model = try await open("Warehouse", server: server)
        model.pin.set(latitude: 30.1, longitude: 31.3)
        await server.failNext("/pin", .answerLost)
        await model.savePin()
        #expect(model.phase == .observed)
        #expect(model.place?.pins.first?.latitude == 30.1)

        // The change and the read that would settle it are both lost: nothing more may be sent.
        model.name = "Depot"
        await server.failNext("/places/", .answerLost)
        await server.failNext("/places/setup", .offline)
        await model.rename()
        #expect(model.phase == .unconfirmed(.rename("Depot")))
        let reopened = try PlaceChangeModel(list: model.list, place: #require(model.place))
        #expect(!reopened.canSend, "leaving the place does not allow a second send")
        await model.delete()
        await model.check()
        #expect(model.phase == .observed)
        let requests = await server.requests
        #expect(requests.filter { $0.hasPrefix("PATCH") }.count == 1)
        #expect(!requests.contains { $0.hasPrefix("DELETE") })

        await server.failNext("/places/", .offline)
        await model.delete()
        #expect(model.phase == .notSaved)
        await model.delete()
        #expect(model.deleted)
    }

    @Test func aPinOutsideTheLimitsIsNotSent() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let model = try await open("Warehouse", server: server)
        model.pin.radius = "5"
        #expect(model.pin.invalidFields == [.latitude, .longitude, .radius])
        await model.savePin()
        #expect(model.showsInvalid)
        #expect(await server.requests.allSatisfy { !$0.hasSuffix("/pin") })
    }

    @Test func aShiftIsPreviewedAndAppliedWithOneKey() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await ShiftsModel(context: owner.context(features: [.attendanceTeam]))
        await model.load()
        let shift = try #require(model.shifts.value?.first)
        await model.open(shift.id)
        #expect(model.selected == nil)
        for person in try #require(model.people.value) {
            model.toggle(person.id)
        }
        let change = try #require(model.selected)
        await model.change.makePreview(change)
        let preview = try #require(model.change.preview)
        #expect(preview.targetCount == 3 && preview.customCount == 1)
        #expect(model.change.confirmation == nil, "replacing a personal schedule must be accepted")
        model.change.replacesCustom = true
        await server.failNext("/assignment", .answerLost)
        await model.change.confirm()
        #expect(model.change.waitsForAnswer)
        await model.change.makePreview(change)
        #expect(model.change.write.unconfirmedDraft != nil, "nothing new while one is unanswered")
        await model.change.write.retry()
        #expect(model.change.write.isSaved)
        let keys = await server.writeKeys
        #expect(keys.count == 2 && keys[0] == keys[1])
        await model.saved()
        #expect(model.shifts.value?.first?.assigned == 3)
    }

    @Test func theWorkingWeekIsPreviewedForEveryoneBeforeItChanges() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await WorkingDaysModel(context: owner.context(features: [.attendanceTeam]))
        await model.load()
        #expect(model.week.count == 7 && model.edited == nil)
        model.set(.sat, to: .working)
        try await model.change.makePreview(#require(model.edited))
        let preview = try #require(model.change.preview)
        #expect(preview.targetCount == 30 && preview.people.count == 25)
        #expect(await server.writeKeys.isEmpty)
        await model.change.confirm()
        #expect(model.change.write.isSaved)
        await model.saved()
        #expect(model.days.value?.week[.sat] == .working)
        #expect(model.edited == nil)
    }

    @Test func aChangeThatCannotBeAppliedSaysWhyAndSendsNothing() async throws {
        let server = PreviewServer(enabling: ["attendance_team"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await WorkingDaysModel(context: owner.context(features: [.attendanceTeam]))
        await model.load()
        for day in WeekDay.allCases {
            model.set(day, to: .inherits)
        }
        try await model.change.makePreview(#require(model.edited))
        #expect(model.change.preview?.reason == "no_changes")
        #expect(model.change.confirmation == nil)
        await model.change.confirm()
        #expect(await server.writeKeys.isEmpty)
    }
}

@MainActor
@Suite("Who is away")
struct AwayTests {
    @Test func onlyApprovedLeaveThatCoversTheDayIsListed() async throws {
        let owner = try await SignedIn(.owner)
        let model = try await AwayModel(context: owner.context())
        await model.load()
        #expect(model.away.map(\.employeeName) == ["Salma Example"])
        model.move(1)
        #expect(model.away.count == 1, "the last day of the leave still counts")
        model.move(1)
        #expect(model.away.isEmpty)
    }

    @Test func someoneWithoutTeamLeaveIsRefused() async throws {
        let employee = try await SignedIn(.employee)
        let context = try await employee.context()
        #expect(!context.can(.management(.leaves)))
        let model = AwayModel(context: context)
        await model.load()
        #expect(model.leave.problem?.kind == .denied)
        #expect(model.away.isEmpty)
    }
}
