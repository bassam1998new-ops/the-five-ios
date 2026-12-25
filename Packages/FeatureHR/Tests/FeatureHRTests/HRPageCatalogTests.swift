import CoreContracts
import DesignSystem
@testable import FeatureHR
import Testing

@Suite("The feature catalogue")
struct HRPageCatalogTests {
    static let pages = HRSpace.allCases.flatMap(HRSpaceDestination.ordered)

    @Test(arguments: pages)
    func everyPageHasANameInBothLanguagesAndAPlace(page: HRSpaceDestination) {
        let entry = page.entry
        for language in [FiveAppLanguage.english, .arabic] {
            #expect(FiveLocalization.text(entry.titleKey, language: language) != entry.titleKey)
        }
        #expect(HRSpaceTab.ordered(for: page.space).contains(entry.tab))
    }

    @Test func theHomeOfEachSpaceIsItsFirstTab() {
        for space in HRSpace.allCases {
            #expect(HRSpaceDestination.ordered(for: space).first?.entry.tab == .home)
            #expect(HRSpaceTab.ordered(for: space).first == .home)
        }
    }

    /// Requests has its own place at the top of home.
    @Test func theManagementHomeListsEveryOtherPageOnce() {
        let all = Set(HRSpaceDestination.ordered(for: .management))
        let listed = ManagementLinks.groups(all).flatMap(\.pages)
        #expect(Set(listed) == all.subtracting([.management(.home), .management(.requests)]))
        #expect(listed.count == Set(listed).count)
    }

    @Test func theManagementHomeListsOnlyWhatMayBeOpened() {
        let groups = ManagementLinks.groups([.management(.requests), .management(.people), .management(.profile)])
        #expect(groups.map(\.pages) == [[.management(.people)], [.management(.profile)]])
    }

    @Test func aFeatureNameTheAppDoesNotKnowIsIgnored() {
        #expect(HRServerFeature.enabled(["leave", "payslip_pdf", "brand_new"]) == [.leave, .payslipPDF])
    }
}
