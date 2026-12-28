import CoreAuth
import CoreContracts
import CoreEntitlements
@testable import FeatureHR
import Foundation
import Testing

@Suite("Spaces and pages from the exact session navigation projection")
struct HRWorkspaceAccessTests {
    private let employeeID = UUID()

    private func authority(
        _ reaches: [String: SectionReach], management: Bool, employee: HREmployeeSpaceAdmission? = nil
    ) -> SessionAuthority {
        let access = employee ?? .linked(employeeID)
        return SessionAuthority(
            organizationName: "Sample", employeeID: access.linkedEmployeeID,
            sections: Set(reaches.keys), reaches: reaches, revision: 1,
            hrSpaces: HRSpaceAdmission(managementHome: management, employee: access)
        )
    }

    private func pages(
        _ authority: SessionAuthority, _ space: HRSpace, features: Set<HRServerFeature> = [.leave, .payslips]
    ) -> Set<HRSpaceDestination>? {
        let grants = HRWorkspaceAccess.grants(authority: authority, features: features)
        return grants.first { $0.space == space }?.destinations
    }

    @Test func anEmployeeGrantNeverInheritsManagementFromEvenAWideReach() {
        let own = authority(["home": .mine, "leaves": .mine, "payroll": .all], management: false)
        #expect(pages(own, .management) == nil)
        #expect(pages(own, .employee) == [
            .employee(.home), .employee(.attendance), .employee(.payslips), .employee(.leave), .employee(.requests),
            .employee(.me),
        ])
    }

    @Test func managementHomeNeedsNoWideReachButOtherPagesStillDo() {
        let homeOnly = authority(["home": .mine], management: true, employee: .limited)
        #expect(pages(homeOnly, .management) == [.management(.home), .management(.profile)])
        let lead = authority(["home": .team, "leaves": .team, "people": .team, "payroll": .none], management: true)
        #expect(pages(lead, .management) == [
            .management(.home), .management(.requests), .management(.leaves), .management(.profile),
        ])
    }

    @Test func everyonesAttendanceAndThePlacesNeedACompanyWideReach() throws {
        let whole: Set<HRSpaceDestination> = [.management(.attendance), .management(.workplaces)]
        let team = authority(["home": .team, "fingerprint": .team], management: true)
        #expect(try #require(pages(team, .management, features: [.attendanceTeam])).isDisjoint(with: whole))
        let company = authority(["home": .all, "fingerprint": .all], management: true)
        #expect(try #require(pages(company, .management, features: [.attendanceTeam])).isSuperset(of: whole))
        #expect(try #require(pages(company, .management, features: [.attendance, .checkin])).isDisjoint(with: whole))
    }

    @Test func paidPayrollFinanceNeedsBothCompanyWideReachesAndEveryFeature() throws {
        let finance = HRSpaceDestination.management(.finance)
        let features: Set<HRServerFeature> = [.finance, .payroll, .reportCharts]
        let both = authority(["home": .all, "finance": .all, "payroll": .all], management: true)
        #expect(try #require(pages(both, .management, features: features)).contains(finance))
        for missing in features {
            #expect(try !#require(pages(both, .management, features: features.subtracting([missing])))
                .contains(finance))
        }
        for weaker in [SectionReach.none, .mine, .team] {
            let weakFinance = authority(["home": .all, "finance": weaker, "payroll": .all], management: true)
            let weakPayroll = authority(["home": .all, "finance": .all, "payroll": weaker], management: true)
            #expect(try !#require(pages(weakFinance, .management, features: features)).contains(finance))
            #expect(try !#require(pages(weakPayroll, .management, features: features)).contains(finance))
        }
        let absent = authority(["home": .all, "finance": .all], management: true)
        #expect(try !#require(pages(absent, .management, features: features)).contains(finance))
    }

    @Test func aClosedManagementHomeDoesNotCloseAnIndependentlyAdmittedEmployeeSpace() {
        let record = authority(["home": .none, "people": .all], management: false)
        #expect(pages(record, .management) == nil)
        #expect(pages(record, .employee)?.contains(.employee(.home)) == true)
    }

    @Test func aMissingProjectionNeverInfersAnySpaceOrAction() {
        let record = SessionAuthority(
            organizationName: "Sample", employeeID: employeeID, sections: ["home", "people", "documents"],
            reaches: ["home": .all, "people": .all, "documents": .all], revision: 1
        )
        #expect(HRWorkspaceAccess.grants(authority: record, features: [.people]).isEmpty)
        #expect(HRWorkspaceAccess.capabilities(authority: record, features: [.documents, .uploads]).isEmpty)
    }

    @Test func aReachWithoutTheSectionGrantsNoPagePastHome() {
        let record = SessionAuthority(
            organizationName: "Sample", employeeID: nil, sections: ["home"],
            reaches: ["home": .all, "people": .all], revision: 1,
            hrSpaces: HRSpaceAdmission(managementHome: true, employee: .none)
        )
        #expect(pages(record, .management, features: [.people]) == [.management(.home), .management(.profile)])
        #expect(pages(record, .employee) == nil)
    }

    @Test func limitedIsOnlyHomeAndMeAndNoneHasNoEmployeeSpace() {
        let office = authority(["home": .all, "people": .all], management: true, employee: .limited)
        #expect(pages(office, .employee, features: Set(HRServerFeature.allCases)) == [.employee(.home), .employee(.me)])
        #expect(pages(office, .management) != nil)
        let none = authority(["home": .all, "people": .all], management: true, employee: HREmployeeSpaceAdmission.none)
        #expect(pages(none, .employee) == nil)
        let denied = authority(["home": .all, "me": .none], management: true, employee: .limited)
        #expect(pages(denied, .employee) == nil)
    }

    @Test func personalDenialsAndDisabledFeaturesRemainSeparateFromSpaceEntry() throws {
        let denied = authority(
            ["home": .mine, "payroll": .none, "payslips-mine": .none, "leave-mine": .none, "me": .none],
            management: false
        )
        let own = try #require(pages(denied, .employee, features: [.leave, .payslips]))
        #expect(!own.contains(.employee(.payslips)))
        #expect(!own.contains(.employee(.leave)))
        #expect(!own.contains(.employee(.me)))
        #expect(own.contains(.employee(.home)))
        let permitted = authority(["home": .all, "people": .all, "finance": .all], management: true)
        #expect(try !#require(pages(permitted, .management)).contains(.management(.people)))
        #expect(try #require(pages(permitted, .management, features: [.people])).contains(.management(.people)))
    }
}
