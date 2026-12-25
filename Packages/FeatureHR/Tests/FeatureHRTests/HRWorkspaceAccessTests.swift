import CoreAuth
import CoreContracts
import CoreEntitlements
@testable import FeatureHR
import Foundation
import Testing

@Suite("Spaces and pages from the server's permission record")
struct HRWorkspaceAccessTests {
    private let employeeID = UUID()

    private func authority(_ reaches: [String: SectionReach], linked: Bool = true) -> SessionAuthority {
        SessionAuthority(
            organizationName: "Sample", employeeID: linked ? employeeID : nil,
            sections: Set(reaches.keys), reaches: reaches, revision: 1
        )
    }

    private func pages(
        _ authority: SessionAuthority, _ space: HRSpace, features: Set<HRServerFeature> = [.leave, .payslips]
    ) -> Set<HRSpaceDestination>? {
        let grants = HRWorkspaceAccess.grants(authority: authority, features: features)
        return grants.first { $0.space == space }?.destinations
    }

    @Test func someoneWhoOnlySeesTheirOwnDataHasNoManagementSpace() {
        let own = authority(["home": .mine, "leaves": .mine, "payroll": .mine])
        #expect(pages(own, .management) == nil)
        #expect(pages(own, .employee) == [
            .employee(.home), .employee(.attendance), .employee(.payslips), .employee(.leave), .employee(.requests),
            .employee(.me),
        ])
    }

    @Test func aTeamReachOpensManagementWithOnlyThatWork() {
        let lead = authority(["home": .team, "leaves": .team, "people": .team, "payroll": .none])
        #expect(pages(lead, .management) == [
            .management(.home), .management(.requests), .management(.leaves), .management(.profile),
        ])
    }

    @Test func everyonesAttendanceAndThePlacesNeedACompanyWideReach() throws {
        let whole: Set<HRSpaceDestination> = [.management(.attendance), .management(.workplaces)]
        let team = authority(["home": .team, "fingerprint": .team])
        #expect(try #require(pages(team, .management, features: [.attendanceTeam])).isDisjoint(with: whole))
        let company = authority(["home": .all, "fingerprint": .all])
        #expect(try #require(pages(company, .management, features: [.attendanceTeam])).isSuperset(of: whole))
        #expect(try #require(pages(company, .management, features: [.attendance, .checkin])).isDisjoint(with: whole))
    }

    @Test func aClosedHomeKeepsManagementClosed() {
        #expect(pages(authority(["home": .none, "people": .all]), .management) == nil)
        #expect(pages(authority(["people": .all]), .management) == nil)
    }

    @Test func aReachWithoutTheSectionGrantsNothing() {
        let record = SessionAuthority(
            organizationName: "Sample", employeeID: nil, sections: ["home"],
            reaches: ["home": .all, "people": .all], revision: 1
        )
        #expect(pages(record, .management) == nil)
    }

    @Test func anUnlinkedPersonGetsOnlyHomeAndMe() {
        let office = authority(["home": .all, "people": .all], linked: false)
        #expect(pages(office, .employee) == [.employee(.home), .employee(.me)])
        #expect(pages(office, .management) != nil)
    }

    @Test func aFeatureTheServerHasNotTurnedOnHasNoPage() throws {
        let owner = authority(["home": .all, "people": .all, "finance": .all])
        #expect(try !#require(pages(owner, .management)).contains(.management(.people)))
        #expect(try #require(pages(owner, .management, features: [.people])).contains(.management(.people)))
    }
}
