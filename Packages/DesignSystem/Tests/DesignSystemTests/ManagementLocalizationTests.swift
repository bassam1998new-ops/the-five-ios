@testable import DesignSystem
import Testing

struct ManagementLocalizationTests {
    @Test func managementNamedCatalogHasExactEnglishArabicParity() {
        let english = FiveFeatureLocalization.keys(language: .english, table: "ManagementJourney")
        let arabic = FiveFeatureLocalization.keys(language: .arabic, table: "ManagementJourney")
        #expect(english.count >= 50)
        #expect(english == arabic)
        for key in english {
            for language in FiveAppLanguage.allCases {
                let value = FiveFeatureLocalization.exactText(key, language: language, table: "ManagementJourney")
                #expect(value != nil)
                #expect(value?.isEmpty == false)
                #expect(value != key)
            }
        }
        #expect(FiveFeatureLocalization
            .text("management.home", language: .english, table: "ManagementJourney") == "Management Dashboard")
        #expect(FiveFeatureLocalization
            .text("management.home", language: .arabic, table: "ManagementJourney") == "لوحة الإدارة")
    }
}
