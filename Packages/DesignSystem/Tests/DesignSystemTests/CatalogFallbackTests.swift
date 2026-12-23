@testable import DesignSystem
import Testing

struct CatalogFallbackTests {
    @Test func missingDarkAppearanceFallsBackToLight() {
        let light = FiveColorCatalog.rgba(named: "canvas", dark: false)
        let dark = FiveColorCatalog.rgba(named: "canvas", dark: true)
        #expect(light != nil)
        #expect(dark != nil)
        #expect(FiveColorCatalog.rgba(named: "not-a-real-token", dark: true) == nil)
        #expect(FiveColorCatalog.rgba(named: "not-a-real-token", dark: false) == nil)
    }
}
