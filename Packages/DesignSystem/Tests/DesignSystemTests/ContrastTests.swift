@testable import DesignSystem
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
        try assertHexContrast(foreground: "#D70015", background: "#FFFFFF", minimum: 4.5)
        try assertHexContrast(foreground: "#FF7A7E", background: "#1C1C1E", minimum: 4.5)
    }

    @Test func statusBadgesMeetTextContrast() throws {
        let pairs = [
            ("badgePendingFg", "badgePendingBg"),
            ("badgeApprovedFg", "badgeApprovedBg"),
            ("badgeRejectedFg", "badgeRejectedBg"),
            ("badgeDraftFg", "badgeDraftBg"),
            ("badgeOverdueFg", "badgeOverdueBg"),
        ]
        for (foreground, background) in pairs {
            try assertContrast(foreground, on: background, dark: false, minimum: 4.5)
            try assertContrast(foreground, on: background, dark: true, minimum: 4.5)
        }
        let pending = try AssetCatalog.appearances(named: "badgePendingFg").light
        #expect(pending.red == 0x8F)
        #expect(pending.green == 0x56)
        #expect(pending.blue == 0x06)
    }

    @Test func moduleAccentsMeetIconContrastOnWhite() throws {
        let modules = [
            "moduleAccentLeave",
            "moduleAccentAttendance",
            "moduleAccentPayroll",
            "moduleAccentTeam",
            "moduleAccentWorkplace",
            "moduleAccentFinance",
            "moduleAccentRequests",
            "moduleAccentPolicies",
        ]
        for name in modules {
            let color = try AssetCatalog.appearances(named: name).light
            let ratio = FiveContrast.ratio(
                foreground: color.srgb,
                background: FiveSRGB(red: 1, green: 1, blue: 1)
            )
            #expect(ratio >= 3.0, "\(name) contrast \(ratio) < 3.0")
        }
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

    private func assertHexContrast(foreground: String, background: String, minimum: Double) throws {
        guard let fg = ColorParser.parse(foreground), let bg = ColorParser.parse(background) else {
            Issue.record("Unable to parse contrast pair")
            return
        }
        let ratio = FiveContrast.ratio(foreground: fg.srgb, background: bg.srgb)
        #expect(ratio >= minimum)
    }
}
