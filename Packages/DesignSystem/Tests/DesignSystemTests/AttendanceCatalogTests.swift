@testable import DesignSystem
import Testing

@Suite("Attendance and document words")
struct AttendanceCatalogTests {
    @Test(arguments: ["Attendance", "Documents"])
    func englishAndArabicHaveTheSameKeys(table: String) {
        let english = FiveFeatureLocalization.keys(language: .english, table: table)
        #expect(!english.isEmpty)
        #expect(english == FiveFeatureLocalization.keys(language: .arabic, table: table))
    }
}
