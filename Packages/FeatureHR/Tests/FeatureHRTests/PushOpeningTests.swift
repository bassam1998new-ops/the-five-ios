import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Testing

@Suite("Tapped push")
struct PushOpeningTests {
    static let pages: [(String, HRSpaceDestination)] = [
        ("leave_requested", .management(.leaves)),
        ("leave_withdrawn", .management(.leaves)),
        ("leave_approved", .employee(.leave)),
        ("leave_rejected", .employee(.leave)),
        ("attendance_approved", .employee(.attendance)),
        ("attendance_rejected", .employee(.attendance)),
        ("leave_question", .employee(.leave)),
        ("leave_replied", .management(.leaves)),
        ("attendance_question", .employee(.attendance)),
        ("hiring", .management(.hiringPipeline)),
        ("payroll", .management(.payrollRuns)),
    ]

    private func opening(_ type: String, _ allowed: Set<HRSpaceDestination>) throws -> PushOpening {
        let payload = try #require(PushPayload(userInfo: ["id": "1", "type": type]))
        return PushOpening(payload.kind, features: [], allowed: allowed.contains)
    }

    @Test(arguments: pages)
    func eachTypeOpensItsPageOnlyForSomeoneWhoMaySeeIt(type: String, page: HRSpaceDestination) throws {
        #expect(try opening(type, [page]) == .page(page))
        #expect(try opening(type, []) == .notificationList(refused: true))
    }

    @Test func theNextPageIsUsedWhenTheFirstIsNotAllowed() throws {
        #expect(try opening("hiring", [.management(.candidates)]) == .page(.management(.candidates)))
        #expect(try opening("payroll", [.management(.payrollOverview)]) == .page(.management(.payrollOverview)))
        #expect(try opening("attendance_approved", [.employee(.home)]) == .page(.employee(.home)))
    }

    @Test(arguments: ["brand_new", "leave", "attendance", "approval", "permissions_updated"])
    func aTypeWithoutOnePageOpensTheList(type: String) throws {
        let everything = Set(Self.pages.map(\.1))
        #expect(try opening(type, everything) == .notificationList(refused: false))
    }
}
