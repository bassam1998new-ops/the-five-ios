import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Testing

@MainActor
@Suite("Today on the employee home")
struct HomeTodayTests {
    private let features: Set<HRServerFeature> = [.home, .attendance]

    private func model(
        _ person: PreviewPerson = .employee, serving: Set<HRServerFeature>, on: Set<HRServerFeature>
    ) async throws -> (EmployeeHomeModel, SignedIn) {
        let me = try await SignedIn(person, server: PreviewServer(enabling: serving))
        let model = try await EmployeeHomeModel(context: me.context(
            features: on,
            destinations: [.employee(.home), .employee(.attendance)]
        ))
        await model.load()
        return (model, me)
    }

    @Test func theRecordedPunchIsShownAndNothingIsFilledIn() async throws {
        let (model, _) = try await model(serving: features, on: features)
        let today = try #require(model.todayAttendance)
        #expect(today.state == .late)
        #expect(today.checkInAt != nil)
        #expect(today.checkOutAt == nil)
    }

    @Test func aDayWithoutAPunchIsExplicitlyNotStarted() async throws {
        let (model, _) = try await model(.lead, serving: features, on: features)
        #expect(model.showsToday && model.todayAttendance?.state == .notStarted)
        #expect(model.todayAttendance?.checkInAt == nil && model.recordedDay.problem == nil)
    }

    @Test(arguments: [[.home], [.attendance], []] as [Set<HRServerFeature>])
    func aSwitchedOffFeatureIsNotEvenAsked(on: Set<HRServerFeature>) async throws {
        let (model, me) = try await model(serving: features, on: on)
        #expect(model.todayAttendance == nil)
        #expect(await !me.server.requests.contains { $0.contains("/v1/attendance/me/day") })
    }

    @Test func aRefusedReadIsNotAnEmptyDay() async throws {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: features))
        let model = try await EmployeeHomeModel(context: me.context(
            features: features,
            destinations: [.employee(.home), .employee(.attendance)]
        ))
        await me.server.failNext("/v1/attendance/me/day", .refused(status: 403, code: "forbidden"))
        await model.load()
        #expect(model.todayAttendance == nil && model.recordedDay.problem?.kind == .denied)
    }
}
