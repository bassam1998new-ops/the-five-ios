@testable import DesignSystem
import Testing

struct DesignTokenTests {
    @Test func canonicalColorHexValuesMatchSettingsV85() {
        #expect(ColorTokens.brand.hex == "#0011A8")
        #expect(ColorTokens.page.hex == "#F3F6FC")
        #expect(ColorTokens.group.hex == "#F2F2F7")
        #expect(ColorTokens.surface.hex == "#FFFFFF")
        #expect(ColorTokens.ink.hex == "#0F1733")
        #expect(ColorTokens.text.hex == "#2B3350")
        #expect(ColorTokens.brandPress.hex == "#000D80")
        #expect(ColorTokens.brandTint.hex == "#EEF0FC")
        #expect(ColorTokens.done.hex == "#1F9D55")
        #expect(ColorTokens.attention.hex == "#FF9F0A")
        #expect(ColorTokens.failed.hex == "#D93A3A")
        #expect(ColorTokens.info.hex == "#2F6CB5")
        #expect(ColorTokens.tintPress.hex == "#D6DCF8")
    }

    @Test func spacingRadiiTapTargetAndLightOnlyInvariant() {
        #expect(SpacingTokens.scale == [4, 8, 12, 16, 20, 24, 32])
        #expect(RadiusTokens.canonical == [12, 20, 28])
        #expect(RadiusTokens.control == 12)
        #expect(RadiusTokens.card == 20)
        #expect(RadiusTokens.alert == 28)
        #expect(RadiusTokens.sheet == 28)
        #expect(SpacingTokens.minTapTarget >= 44)
        #expect(DesignTokens.isLightOnly)
        #expect(DesignTokens.appearance == .light)
        #expect(MotionTokens.standard.quickMs == 180)
        #expect(MotionTokens.reduced.isReducedMotion)
        #expect(MotionTokens.resolved(reduceMotion: true).flowMs == 1)
    }

    @Test func coreForegroundBackgroundPairsMeetWcagAA() {
        let pairs: [(TokenColor, TokenColor)] = [
            (ColorTokens.ink, ColorTokens.page),
            (ColorTokens.ink, ColorTokens.surface),
            (ColorTokens.text, ColorTokens.surface),
            (ColorTokens.text, ColorTokens.page),
            (ColorTokens.textQuiet, ColorTokens.surface),
            (ColorTokens.brand, ColorTokens.surface),
            (ColorTokens.surface, ColorTokens.brand),
            (ColorTokens.surface, ColorTokens.brandPress),
            (ColorTokens.brandInk, ColorTokens.brandTint),
            (ColorTokens.surface, ColorTokens.failed),
            (ColorTokens.failedInk, ColorTokens.failedTint),
            (ColorTokens.doneInk, ColorTokens.doneTint),
            (ColorTokens.attentionInk, ColorTokens.attentionTint),
            (ColorTokens.infoInk, ColorTokens.infoTint),
            (ColorTokens.surface, ColorTokens.info),
        ]
        for (foreground, background) in pairs {
            #expect(foreground.contrastRatio(against: background) >= 4.5)
        }
    }
}
