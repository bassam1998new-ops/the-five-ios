@testable import DesignSystem
import Foundation
import Testing

struct LayoutAndTypeTests {
    @Test func concentricRadiusMath() {
        #expect(FiveRadius.innerRadius(outer: 44, padding: 16) == 28)
        #expect(FiveRadius.innerRadius(outer: 28, padding: 10) == 18)
        #expect(FiveRadius.innerRadius(outer: 30, padding: 8) == 22)
        #expect(FiveRadius.innerRadius(outer: 18, padding: 6) == 12)
        #expect(FiveRadius.innerRadius(outer: 12, padding: 8) == 8)
        #expect(FiveRadius.innerRadius(outer: 10, padding: 8) == 8)
    }

    @Test func spacingUsesFourPointGrid() {
        for value in FiveSpacing.scale {
            #expect(FiveSpacing.isOnGrid(value))
        }
        #expect(FiveSpacing.isOnGrid(CGFloat.five.screenMargin))
        #expect(FiveSpacing.isOnGrid(CGFloat.five.space16))
        #expect(CGFloat.five.minTapTarget >= 44)
        #expect(CGFloat.five.scrollBottomInset == 110)
        #expect(CGFloat.five.scrollBottomInsetWithSearch == 174)
    }

    @Test func arabicTrackingIsAlwaysZero() {
        for role in FiveTextRole.allCases {
            #expect(FiveTypography.tracking(for: role, arabic: true) == 0)
        }
        #expect(FiveTypography.tracking(for: .largeTitle, arabic: false) == -0.4)
        #expect(FiveTypography.tracking(for: .title3, arabic: false) == -0.2)
        #expect(FiveTypography.tracking(for: .body, arabic: false) == 0)
    }

    @Test func westernDigitsForArabicLocales() {
        for identifier in ["ar_EG", "ar_SA"] {
            let locale = Locale(identifier: identifier)
            let western = FiveLocale.westernDigits(for: locale)
            #expect(western.numberingSystem.identifier == "latn")
            let components = Locale.Components(locale: western)
            #expect(components.numberingSystem == Locale.NumberingSystem("latn"))
            let formatted = FiveLocale.formatDecimal(14250, locale: locale)
            #expect(formatted.contains("0") || formatted.contains("1") || formatted.contains("4"))
            #expect(!formatted.contains("٠"))
            #expect(!formatted.contains("١"))
            #expect(!formatted.contains("٢"))
            #expect(!formatted.contains("٤"))
            let integer = FiveLocale.formatInteger(12, locale: locale)
            #expect(integer.contains("1"))
            #expect(integer.contains("2"))
            #expect(!integer.contains("١"))
        }
    }

    @Test func noBundledFontFiles() throws {
        let roots = [TokenFixture.designSystemRootURL, TokenFixture.appShellRootURL]
        let forbidden = Set(["ttf", "otf"])
        for root in roots {
            guard FileManager.default.fileExists(atPath: root.path) else {
                continue
            }
            let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            while let url = enumerator?.nextObject() as? URL {
                #expect(!forbidden.contains(url.pathExtension.lowercased()), "Bundled font \(url.lastPathComponent)")
            }
        }
        let infoPlist = TokenFixture.appShellRootURL.appendingPathComponent("Info.plist")
        let plist = try String(contentsOf: infoPlist, encoding: .utf8)
        #expect(!plist.contains("UIAppFonts"))
    }
}
