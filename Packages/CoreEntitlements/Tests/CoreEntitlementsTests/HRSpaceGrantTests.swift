import CoreContracts
@testable import CoreEntitlements
import Foundation
import Testing

@Suite("Spaces and pages of a session")
struct HRSpaceGrantTests {
    private let management = HRSpaceGrant(space: .management, destinations: [.management(.people), .management(.home)])
    private let employee = HRSpaceGrant(space: .employee, destinations: [.employee(.me), .employee(.home)])

    private func session(
        _ grants: [HRSpaceGrant], product: ProductVisibility = .enabled
    ) -> EntitlementSession {
        EntitlementSession(
            scope: fixtureEntitlementScope(), validUntil: fixtureNow.addingTimeInterval(60),
            products: [.init(product: .hr, visibility: product)], capabilities: [], hrSpaceGrants: grants
        )
    }

    @Test func managementComesFirstAndPagesKeepTheirOrder() {
        let session = session([employee, management])
        #expect(session.hrSpaces(at: fixtureNow) == [.management, .employee])
        #expect(session.hrPages(in: .management, at: fixtureNow) == [.management(.home), .management(.people)])
        #expect(session.hrPages(in: .employee, at: fixtureNow) == [.employee(.home), .employee(.me)])
    }

    @Test func aSpaceThatWasNotGrantedIsNotThere() {
        let session = session([employee])
        #expect(session.hrSpaces(at: fixtureNow) == [.employee])
        #expect(session.hrPages(in: .management, at: fixtureNow).isEmpty)
    }

    @Test func nothingIsLeftOnceTheSessionIsOutOfDate() {
        #expect(session([employee, management]).hrSpaces(at: fixtureNow.addingTimeInterval(60)).isEmpty)
        #expect(session([management], product: .hidden).hrSpaces(at: fixtureNow).isEmpty)
        #expect(EntitlementSession().hrSpaces(at: fixtureNow).isEmpty)
    }

    @Test func aBrokenGrantClosesEverything() {
        let mixed = HRSpaceGrant(space: .employee, destinations: [.management(.payrollRuns)])
        #expect(session([mixed, management]).hrSpaces(at: fixtureNow).isEmpty)
        #expect(session([management, management]).hrSpaces(at: fixtureNow).isEmpty)
    }
}
