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
        let model = try await EmployeeHomeModel(context: me.context(features: on))
        await model.load()
        return (model, me)
    }

    @Test func theRecordedPunchIsShownAndNothingIsFilledIn() async throws {
        let (model, _) = try await model(serving: features, on: features)
        let today = try #require(model.todayAttendance)
        #expect(today.state == .late)
        #expect(today.checkedInAt != nil)
        #expect(today.checkedOutAt == nil)
    }

    @Test func aDayWithoutARecordShowsNoCard() async throws {
        let (model, _) = try await model(.lead, serving: features, on: features)
        #expect(model.showsToday && model.todayAttendance == nil)
    }

    @Test(arguments: [[.home], [.attendance], []] as [Set<HRServerFeature>])
    func aSwitchedOffFeatureIsNotEvenAsked(on: Set<HRServerFeature>) async throws {
        let (model, me) = try await model(serving: features, on: on)
        #expect(model.todayAttendance == nil)
        #expect(await !me.server.requests.contains { $0.hasSuffix("/v1/home") })
    }

    @Test func aRefusedReadShowsNoCard() async throws {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: features))
        let model = try await EmployeeHomeModel(context: me.context(features: features))
        await me.server.failNext("/v1/home", .refused(status: 403, code: "forbidden"))
        await model.load()
        #expect(model.todayAttendance == nil)
    }
}
