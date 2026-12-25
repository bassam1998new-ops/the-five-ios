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
        let model = try await MyAttendanceModel(context: employee.context()) { now }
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
        let model = try await MyAttendanceModel(context: employee.context())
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
        let model = try await MyAttendanceModel(context: office.context())
        model.reason = "Forgot my card"
        await model.send()
        #expect(model.write.problem?.kind == .notFound)
        #expect(model.write.unconfirmedDraft == nil)
    }

    @Test func theMonthAndDayLoadWhenTheServerOffersThem() async throws {
        let server = PreviewServer(enabling: ["attendance"])
        let employee = try await SignedIn(.employee, server: server)
        let model = try await MyAttendanceModel(context: employee.context(features: ["attendance"]))
        await model.load()
        let month = try #require(model.month.value)
        #expect(month.month == model.shownMonth)
        let day = try #require(month.days.first)
        await model.loadDay(day.day)
        #expect(model.dayDetail.value?.events.map(\.kind) == [.checkIn, .checkOut])
        #expect(try WorkplaceTime.clock(of: #require(model.dayDetail.value?.day.checkInAt)) == "09:10")
        #expect(!model.canGoForward)
        await model.moveMonth(-1)
        #expect(model.month.value?.month == model.shownMonth)
    }
}

@MainActor
@Suite("Team attendance and places")
struct AttendanceAdminTests {
    @Test func theDayShowsTheRealNumbersAndAPersonsMonth() async throws {
        let server = PreviewServer(enabling: ["checkin"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await TeamAttendanceModel(context: owner.context(features: ["checkin"]))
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
            context: owner.context(features: ["checkin"]), person: person, month: model.thisMonth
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
        let server = PreviewServer(enabling: ["checkin"])
        let lead = try await SignedIn(.lead, server: server)
        let context = try await lead.context(features: ["checkin"])
        #expect(!context.can(.management(.attendance)))
        #expect(!context.can(.management(.workplaces)))
        var reported: [APIProblem.Kind] = []
        let model = try await TeamAttendanceModel(
            context: lead.context(features: ["checkin"], report: { reported.append($0.kind) })
        )
        await model.load()
        #expect(model.sheet.value == nil)
        #expect(model.sheet.problem?.kind == .denied)
        #expect(reported == [.denied])
    }

    @Test func aPlaceIsValidatedAndSavedOnce() async throws {
        let server = PreviewServer(enabling: ["checkin"])
        let owner = try await SignedIn(.owner, server: server)
        let model = try await PlacesModel(context: owner.context(features: ["checkin"]))
        await model.load()
        model.draft.name = "Sample Branch"
        model.draft.latitude = "91"
        model.draft.longitude = "31.2"
        model.draft.radius = "5"
        #expect(model.draft.invalidFields == [.latitude, .radius])
        await model.save()
        #expect(await server.writeKeys.isEmpty)
        model.draft.latitude = "٣٠٫٠٥"
        model.draft.radius = "۲۰۰"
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
}
