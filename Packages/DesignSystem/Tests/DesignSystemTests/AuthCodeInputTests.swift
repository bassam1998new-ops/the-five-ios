@testable import DesignSystem
import Testing

@MainActor
struct AuthCodeInputTests {
    @Test func normalizesArabicAndPersianDecimalDigitsToWestern() {
        #expect(FiveVerificationCodeField.normalized("\u{0661}\u{0662}\u{06F3}\u{06F4}56", length: 6) == "123456")
    }

    @Test func fullCodePastePreservesLeadingZerosAndIgnoresSeparators() {
        #expect(FiveVerificationCodeField.normalized(" 00-12 34\n", length: 6) == "001234")
    }

    @Test func rejectsNonDecimalCharactersAndBoundsCodeLength() {
        #expect(FiveVerificationCodeField.normalized("1x2\u{00B2}3\u{2163}4\u{1F600}567", length: 6) == "123456")
        #expect(FiveVerificationCodeField.normalized("abc", length: 6).isEmpty)
        #expect(FiveVerificationCodeField.normalized("123", length: 0).isEmpty)
    }
}
