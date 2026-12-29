@testable import DesignSystem
import Foundation
import Testing

struct ColorTokensTests {
    @Test func everySemanticColorHasLightAndDarkAppearances() throws {
        let names = try AssetCatalog.colorSetNames()
        #expect(!names.isEmpty)
        for name in FiveColorCatalog.assetNames {
            #expect(names.contains(name), "Missing color set \(name)")
            let appearances = try AssetCatalog.appearances(named: name)
            #expect(appearances.light.alpha > 0)
            #expect(appearances.dark.alpha > 0)
        }
    }

    @Test func assetCatalogMatchesTokensJSON() throws {
        let tokens = try TokenFixture.loadTokens()
        guard
            let semantic = tokens["semantic"] as? [String: Any],
            let lightRoot = semantic["light"] as? [String: Any],
            let darkRoot = semantic["dark"] as? [String: Any],
            let lightColors = lightRoot["color"],
            let darkColors = darkRoot["color"]
        else {
            Issue.record("tokens.json is missing semantic colors")
            return
        }
        let light = TokenSemantics.flatten(lightColors)
        let dark = TokenSemantics.flatten(darkColors)
        #expect(light["primaryAction"] == "#0011A8")
        #expect(light["brandMark"] == "#0011A8")
        #expect(light["badgePendingFg"] == "#8A5A00")
        #expect(light["canvas"] == "#F3F6FC")
        #expect(light["activePill"] == "#EEF0FC")
        #expect(light["identityInk"] == "#161719")
        #expect(light["badgeAccentFg"] == "#0011A8")
        #expect(dark["primaryAction"] == "#4A5AF0")
        #expect(dark["brandMark"] == "#7A88FF")
        #expect(dark["badgePendingFg"] == "#FFB340")

        for (name, value) in light {
            guard let expected = ColorParser.parse(value) else {
                Issue.record("Unparsed light token \(name)=\(value)")
                continue
            }
            let actual = try AssetCatalog.appearances(named: name).light
            #expect(actual == expected, "Light \(name) expected \(expected) got \(actual)")
        }
        for (name, value) in dark {
            guard let expected = ColorParser.parse(value) else {
                Issue.record("Unparsed dark token \(name)=\(value)")
                continue
            }
            let actual = try AssetCatalog.appearances(named: name).dark
            #expect(actual == expected, "Dark \(name) expected \(expected) got \(actual)")
        }
    }

    @Test func catalogLoadsFromModuleBundle() {
        #expect(FiveColorCatalog.bundle.bundleIdentifier != nil || FiveColorCatalog.bundle.bundlePath.isEmpty == false)
        for name in ["canvas", "primaryAction", "brandMark", "badgePendingFg"] {
            #expect(FiveColorCatalog.rgba(named: name, dark: false) != nil)
            #expect(FiveColorCatalog.rgba(named: name, dark: true) != nil)
        }
    }
}
