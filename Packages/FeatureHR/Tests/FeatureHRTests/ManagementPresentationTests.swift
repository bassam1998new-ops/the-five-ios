@testable import FeatureHR
import Testing

@Suite("Management decorative identity")
struct ManagementPresentationTests {
    @Test func initialsUseOnlyRealNameGraphemes() {
        #expect(ManagementRecordPresentation.initials(" Mona   Sample ") == "MS")
        #expect(ManagementRecordPresentation.initials("Cher") == "C")
        #expect(ManagementRecordPresentation.initials("  ") == "")
        #expect(ManagementRecordPresentation.initials("A\u{301} Beta") == "A\u{301}B")
        let arabic = "\u{0645}\u{0631}\u{064A}\u{0645} \u{0639}\u{0644}\u{064A}"
        #expect(ManagementRecordPresentation.initials(arabic) == "\u{0645}\u{0639}")
    }
}
