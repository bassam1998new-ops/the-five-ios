@testable import DesignSystem
import Foundation
import SwiftUI
import Testing

struct TypographyLocaleTests {
    @Test func ltrRtlAndMonoFamiliesMatchRoles() {
        #expect(TypographyTokens.family(for: .screenTitle, layoutDirection: .leftToRight) == .poppins)
        #expect(TypographyTokens.family(for: .sectionTitle, layoutDirection: .leftToRight) == .poppins)
        #expect(TypographyTokens.family(for: .body, layoutDirection: .leftToRight) == .mulish)
        #expect(TypographyTokens.family(for: .body, layoutDirection: .rightToLeft) == .cairo)
        #expect(TypographyTokens.family(for: .screenTitle, layoutDirection: .rightToLeft) == .cairo)
        #expect(TypographyTokens.family(for: .monoData, layoutDirection: .leftToRight) == .splineSansMono)
        #expect(TypographyTokens.family(for: .monoData, layoutDirection: .rightToLeft) == .splineSansMono)
        #expect(
            TypographyTokens.style(for: .body, layoutDirection: .leftToRight).postScriptName == "Mulish-Regular"
        )
        #expect(
            TypographyTokens.style(for: .screenTitle, layoutDirection: .rightToLeft).postScriptName == "Cairo-Bold"
        )
        #expect(
            TypographyTokens.style(for: .monoData, layoutDirection: .rightToLeft).postScriptName
                == "SplineSansMono-SemiBold"
        )
    }

    @Test func arabicFormattingUsesWesternDigits() throws {
        let locale = DesignLocale.arabic()
        #expect(locale.numberingSystem.identifier == "latn")
        #expect(DesignLocale.english().numberingSystem.identifier == "latn")

        let amount = try #require(
            DesignLocale.decimalFormatter(locale: locale).string(from: NSNumber(value: 2450.50))
        )
        #expect(amount.contains("2"))
        #expect(amount.contains("4"))
        #expect(amount.contains("5"))
        #expect(amount.contains("0"))
        #expect(DesignLocale.containsOnlyWesternDigits(amount))
        #expect(!amount.contains("٢"))

        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.year = 2026
        components.month = 12
        components.day = 23
        let date = try #require(components.date)
        let formattedDate = DesignLocale.dateFormatter(locale: locale).string(from: date)
        #expect(formattedDate.contains("2026") || formattedDate.contains("23"))
        #expect(DesignLocale.containsOnlyWesternDigits(formattedDate))
        #expect(DesignLocale.containsOnlyWesternDigits("1234567890"))
        #expect(!DesignLocale.containsOnlyWesternDigits("١٢٣"))
    }
}
