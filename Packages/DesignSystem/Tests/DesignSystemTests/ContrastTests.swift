@testable import DesignSystem
import Foundation
import Testing

struct ContrastTests {
    @Test func coreTextContrastMeetsWCAG() throws {
        try assertContrast("ink", on: "canvas", dark: false, minimum: 4.5)
        try assertContrast("ink", on: "canvas", dark: true, minimum: 4.5)
        try assertContrast("inkSecondary", on: "surface", dark: false, minimum: 4.5)
        try assertContrast("inkSecondary", on: "surface", dark: true, minimum: 4.5)
        try assertContrast("onPrimaryAction", on: "primaryAction", dark: false, minimum: 4.5)
        try assertContrast("onPrimaryAction", on: "primaryAction", dark: true, minimum: 4.5)
        try assertContrast("brandMark", on: "surface", dark: false, minimum: 4.5)
        try assertContrast("brandMark", on: "surface", dark: true, minimum: 4.5)
        try assertContrast("identityInk", on: "surface", dark: false, minimum: 4.5)
        try assertContrast("identityInk", on: "surface", dark: true, minimum: 4.5)
        try assertContrast("destructive", on: "surface", dark: false, minimum: 4.5)
        try assertContrast("destructive", on: "surface", dark: true, minimum: 4.5)
    }

    @Test func statusBadgesMeetTextContrast() throws {
        let pairs = [
            ("badgePendingFg", "badgePendingBg"),
            ("badgeApprovedFg", "badgeApprovedBg"),
            ("badgeRejectedFg", "badgeRejectedBg"),
            ("badgeDraftFg", "badgeDraftBg"),
            ("badgeOverdueFg", "badgeOverdueBg"),
            ("badgeAccentFg", "badgeAccentBg"),
        ]
        for (foreground, background) in pairs {
            try assertContrast(foreground, on: background, dark: false, minimum: 4.5)
            try assertContrast(foreground, on: background, dark: true, minimum: 4.5)
        }
        let pending = try AssetCatalog.appearances(named: "badgePendingFg").light
        #expect(pending.red == 0x8A)
        #expect(pending.green == 0x5A)
        #expect(pending.blue == 0x00)
    }

    @Test func moduleAccentsMeetIconContrastOnWhite() throws {
        for name in moduleAccentNames {
            let color = try AssetCatalog.appearances(named: name).light
            let ratio = FiveContrast.ratio(
                foreground: color.srgb,
                background: FiveSRGB(red: 1, green: 1, blue: 1)
            )
            #expect(ratio >= 3.0, "\(name) contrast \(ratio) < 3.0")
        }
    }

    @Test func moduleAccentsMeetIconContrastOnSurfaces() throws {
        for name in moduleAccentNames {
            try assertContrast(name, on: "surface", dark: true, minimum: 3.0)
            try assertContrast(name, on: "elevated", dark: true, minimum: 3.0)
            try assertContrast(name, on: "surface", dark: false, minimum: 3.0)
            try assertContrast(name, on: "grouped", dark: false, minimum: 3.0)
        }
        let leave = try AssetCatalog.appearances(named: "moduleAccentLeave").light
        #expect(leave.red == 0xB3)
        #expect(leave.green == 0x82)
        #expect(leave.blue == 0x0B)
        let teamDark = try AssetCatalog.appearances(named: "moduleAccentTeam").dark
        #expect(teamDark.red == 0x8A)
        #expect(teamDark.green == 0x5B)
        #expect(teamDark.blue == 0xDB)
        let financeDark = try AssetCatalog.appearances(named: "moduleAccentFinance").dark
        #expect(financeDark.red == 0x44)
        #expect(financeDark.green == 0x6C)
        #expect(financeDark.blue == 0xEC)
        let teamLight = try AssetCatalog.appearances(named: "moduleAccentTeam").light
        #expect(teamLight.red == 0x7B)
        #expect(teamLight.green == 0x46)
        #expect(teamLight.blue == 0xD6)
        let financeLight = try AssetCatalog.appearances(named: "moduleAccentFinance").light
        #expect(financeLight.red == 0x2F)
        #expect(financeLight.green == 0x5B)
        #expect(financeLight.blue == 0xEA)
        let leaveDark = try AssetCatalog.appearances(named: "moduleAccentLeave").dark
        #expect(leaveDark.red == 0xB8)
        #expect(leaveDark.green == 0x86)
        #expect(leaveDark.blue == 0x0B)
    }

    @Test func whiteSymbolsReadOnEveryIconTile() throws {
        for name in moduleAccentNames + ["primaryAction", "inkTertiary"] {
            for tile in try [AssetCatalog.appearances(named: name).light, AssetCatalog.appearances(named: name).dark] {
                let ratio = FiveContrast.ratio(foreground: FiveSRGB(red: 1, green: 1, blue: 1), background: tile.srgb)
                #expect(ratio >= 3.0, "white on \(name): \(ratio)")
            }
        }
    }

    @Test func dinaPicturesAreInTheCatalog() {
        let brand = TokenFixture.colorsXcassetsURL.deletingLastPathComponent().appendingPathComponent("Brand.xcassets")
        for pose in DinaPortrait.Pose.allCases {
            let picture = brand.appendingPathComponent("\(pose.rawValue).imageset/\(pose.rawValue).jpg")
            #expect(FileManager.default.fileExists(atPath: picture.path), "\(pose)")
        }
    }

    private var moduleAccentNames: [String] {
        [
            "moduleAccentLeave",
            "moduleAccentAttendance",
            "moduleAccentPayroll",
            "moduleAccentTeam",
            "moduleAccentWorkplace",
            "moduleAccentFinance",
            "moduleAccentRequests",
            "moduleAccentPolicies",
        ]
    }

    private func assertContrast(
        _ foreground: String,
        on background: String,
        dark: Bool,
        minimum: Double
    ) throws {
        let fg = try AssetCatalog.appearances(named: foreground)
        let bg = try AssetCatalog.appearances(named: background)
        let fgColor = dark ? fg.dark : fg.light
        let bgColor = dark ? bg.dark : bg.light
        let ratio = FiveContrast.ratio(foreground: fgColor.srgb, background: bgColor.srgb)
        #expect(ratio >= minimum, "\(foreground)/\(background) dark=\(dark) ratio \(ratio)")
    }
}
