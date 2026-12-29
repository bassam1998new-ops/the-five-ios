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
        #expect(CGFloat.five.screenMargin == 16)
        #expect(CGFloat.five.cardPadding == 16)
        #expect(FiveRadius.card == 20)
        #expect(FiveRadius.groupedCard == 20)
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
            #expect(formatted == "14,250.00")
            assertWesternDigitsOnly(formatted)
            let integer = FiveLocale.formatInteger(12, locale: locale)
            #expect(integer == "12")
            assertWesternDigitsOnly(integer)
        }
    }

    @Test func noBundledFontFiles() throws {
        let roots = [TokenFixture.designSystemRootURL, TokenFixture.appShellRootURL]
        let forbidden = Set(["ttf", "otf"])
        for root in roots {
            #expect(FileManager.default.fileExists(atPath: root.path), "Missing root \(root.path)")
            let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            while let url = enumerator?.nextObject() as? URL {
                #expect(!forbidden.contains(url.pathExtension.lowercased()), "Bundled font \(url.lastPathComponent)")
            }
        }
        let infoPlist = TokenFixture.appShellRootURL.appendingPathComponent("Info.plist")
        let plist = try String(contentsOf: infoPlist, encoding: .utf8)
        #expect(!plist.contains("UIAppFonts"))
        for name in ["project.yml", "AppShell.xcodeproj/project.pbxproj"] {
            let url = TokenFixture.appShellRootURL.appendingPathComponent(name)
            #expect(FileManager.default.fileExists(atPath: url.path), "Missing \(name)")
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains("UIAppFonts"))
            #expect(!text.lowercased().contains(".ttf"))
            #expect(!text.lowercased().contains(".otf"))
        }
    }

    @Test func catalogBundleContainsCompiledOrCopiedAssets() {
        let hasCompiled = FiveColorCatalog.compiledCatalogURL().map {
            FileManager.default.fileExists(atPath: $0.path)
        } ?? false
        let hasCopied = FiveColorCatalog.xcassetsURL() != nil
        #expect(hasCompiled || hasCopied)
        #expect(FiveColorCatalog.rgba(named: "canvas", dark: false) != nil)
        #expect(FiveColorCatalog.rgba(named: "canvas", dark: true) != nil)
    }

    @Test func primitivesMatchTokensJSON() throws {
        let tokens = try TokenFixture.loadTokens()
        guard
            let primitive = tokens["primitive"] as? [String: Any],
            let color = primitive["color"] as? [String: Any],
            let brand = color["brand"] as? [String: Any],
            let brand700 = brand["700"] as? [String: Any],
            let value = brand700["$value"] as? String
        else {
            Issue.record("tokens.json is missing primitive brand.700")
            return
        }
        #expect(value == "#0011A8")
        _ = FivePrimitives.Brand.b700
        _ = FivePrimitives.Neutral.n950
    }

    private func assertWesternDigitsOnly(_ text: String) {
        let eastern = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
        for digit in eastern {
            #expect(!text.contains(digit), "Eastern Arabic digit \(digit) in \(text)")
        }
    }
}
