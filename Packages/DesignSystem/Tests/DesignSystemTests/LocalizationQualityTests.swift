@testable import DesignSystem
import Foundation
import SwiftUI
import Testing

struct LocalizationQualityTests {
    @Test func allOwnedCatalogKeysHaveBothLanguages() {
        let english = FiveLocalization.keys(language: .english)
        let arabic = FiveLocalization.keys(language: .arabic)
        #expect(english.count >= 80)
        #expect(english == arabic)
        for key in english {
            for language in FiveAppLanguage.allCases {
                let value = FiveLocalization.exactText(key, language: language)
                #expect(value != nil)
                #expect(value?.isEmpty == false)
                #expect(value != key)
            }
        }
    }

    @Test func explicitLanguageSwitchDoesNotUseTheSystemLanguage() {
        #expect(FiveLocalization.text("auth.signIn", language: .english) == "Sign in")
        #expect(FiveLocalization.text("auth.signIn", language: .arabic) == "تسجيل الدخول")
        #expect(FiveLocalization.text("shell.languageEnglish", language: .arabic) == "English")
        #expect(FiveLocalization.text("shell.languageArabic", language: .english) == "العربية")
        #expect(FiveAppLanguage.english.layoutDirection == .leftToRight)
        #expect(FiveAppLanguage.arabic.layoutDirection == .rightToLeft)
        #expect(FiveLocalization.text("leave.balanceUnavailable", language: .arabic) == "رصيد الإجازات غير متاح")
    }

    @Test func dateOnlyRejectsInvalidDatesAndKeepsWesternDigits() throws {
        for language in FiveAppLanguage.allCases {
            let leap = try #require(FiveLocalization.dateOnly("2024-02-29", language: language))
            #expect(leap.contains("29"))
            #expect(leap.contains("2024"))
            #expect(!hasEasternDigits(leap))
            let date = try #require(FiveLocalization.dateOnly("2026-12-31", language: language))
            #expect(date.contains("31"))
            #expect(date.contains("2026"))
            #expect(!hasEasternDigits(date))
            let invalidDates = [
                "2026-02-29", "2026-11-31", "2026-00-14", "0000-01-01", "2026-1-01", "2026-01-01Z",
            ]
            for invalid in invalidDates {
                #expect(FiveLocalization.dateOnly(invalid, language: language) == nil)
            }
        }
    }

    @Test func arabicPluralCategoriesAndNumeralPolicy() throws {
        let cases = [
            (0, "zero"), (1, "one"), (2, "two"), (3, "few"), (10, "few"), (11, "many"),
            (99, "many"), (100, "other"), (102, "other"), (103, "few"),
        ]
        for (count, category) in cases {
            #expect(FiveLocalization.pluralCategory(count: count, language: .arabic) == category)
            let rendered = try #require(FiveLocalization.dayCount(count, language: .arabic))
            #expect(!hasEasternDigits(rendered))
            #expect(!rendered.contains("%@"))
        }
        #expect(FiveLocalization.dayCount(1, language: .english) == "1 day")
        #expect(FiveLocalization.dayCount(2, language: .english) == "2 days")
        #expect(FiveLocalization.dayCount(1, language: .arabic) == "يوم واحد")
        #expect(FiveLocalization.dayCount(2, language: .arabic) == "يومان")
        #expect(FiveLocalization.dayCount(3, language: .arabic) == "3 أيام")
        #expect(FiveLocalization.dayCount(-1, language: .arabic) == nil)
    }

    @Test func readFailureAndDeniedCopyCannotMasqueradeAsVerifiedZero() {
        for language in FiveAppLanguage.allCases {
            let zero = FiveReadState.verifiedZero.copy(language: language)
            let unavailable = FiveReadState.unavailable.copy(language: language)
            let denied = FiveReadState.denied.copy(language: language)
            let partial = FiveReadState.partial.copy(language: language)
            #expect(zero.title == "0")
            #expect(unavailable.title != zero.title)
            #expect(denied.title != zero.title)
            #expect(partial.title != zero.title)
            #expect(unavailable.retryTitle != nil)
            #expect(denied.retryTitle == nil)
            #expect(FiveReadState.loading.copy(language: language).retryTitle == nil)
            #expect(FiveReadState.readOnly.copy(language: language).retryTitle == nil)
        }
    }

    @Test func bidiIsolationIsDisplayOnlyAndPreservesIdentifier() {
        #expect(FiveLocalization.isolateLTR("ABC-123") == "\u{2066}ABC-123\u{2069}")
    }

    private func hasEasternDigits(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            (0x0660 ... 0x0669).contains(scalar.value) || (0x06F0 ... 0x06F9).contains(scalar.value)
        }
    }
}
