@testable import DesignSystem
import SwiftUI
import Testing

struct ProductSwitcherTests {
    @Test func zeroProductsUsesStandaloneHeaderWithoutSwitcher() {
        let model = FiveProductSwitcherModel(products: [], currentProductID: nil)
        #expect(model.visibleProducts.isEmpty)
        #expect(model.showsSwitcher == false)
        #expect(model.headerMode == .standalone)
    }

    @Test func oneVisibleEnabledProductIsStandalone() {
        let model = FiveProductSwitcherModel(
            products: [product("hr", visible: true, enabled: true)],
            currentProductID: "hr"
        )
        #expect(model.visibleProducts.map(\.id) == ["hr"])
        #expect(model.showsSwitcher == false)
        #expect(model.headerMode == .standalone)
    }

    @Test func twoVisibleEnabledProductsShowLinkedSwitcher() {
        let model = FiveProductSwitcherModel(
            products: [
                product("hr", visible: true, enabled: true),
                product("workplace", visible: true, enabled: true),
            ],
            currentProductID: "hr"
        )
        #expect(model.visibleProducts.map(\.id) == ["hr", "workplace"])
        #expect(model.showsSwitcher)
        #expect(model.headerMode == .linked)
    }

    @Test func threeVisibleProductsStayLinked() {
        let model = FiveProductSwitcherModel(
            products: [
                product("hr", visible: true, enabled: true),
                product("workplace", visible: true, enabled: true),
                product("finance", visible: true, enabled: true),
            ],
            currentProductID: "finance"
        )
        #expect(model.visibleProducts.count == 3)
        #expect(model.showsSwitcher)
        #expect(model.headerMode == .linked)
    }

    @Test func hiddenProductsAreExcluded() {
        let model = FiveProductSwitcherModel(
            products: [
                product("hr", visible: true, enabled: true),
                product("workplace", visible: false, enabled: true),
                product("finance", visible: true, enabled: true),
            ],
            currentProductID: "hr"
        )
        #expect(model.visibleProducts.map(\.id) == ["hr", "finance"])
        #expect(model.showsSwitcher)
    }

    @Test func unreleasedDisabledProductsAreExcluded() {
        let model = FiveProductSwitcherModel(
            products: [
                product("hr", visible: true, enabled: true),
                product("workplace", visible: true, enabled: false, locked: false),
            ],
            currentProductID: "hr"
        )
        #expect(model.visibleProducts.map(\.id) == ["hr"])
        #expect(model.showsSwitcher == false)
        #expect(model.headerMode == .standalone)
        #expect(model.visibleProducts.contains { $0.statusLabel != nil } == false)
    }

    @Test func lockedVisibleRowsStayFlaggedAndSelectableForSwitcherCount() {
        let locked = product("finance", visible: true, enabled: false, locked: true)
        let model = FiveProductSwitcherModel(
            products: [
                product("hr", visible: true, enabled: true),
                locked,
            ],
            currentProductID: "hr"
        )
        #expect(model.visibleProducts.map(\.id) == ["hr", "finance"])
        #expect(model.visibleProducts.last?.isLocked == true)
        #expect(model.visibleProducts.last?.showsLockIcon == true)
        #expect(model.showsSwitcher)
        #expect(model.headerMode == .linked)
    }

    @Test func switcherSourcesNeverContainSoonLabels() throws {
        let root = TokenFixture.designSystemRootURL.appendingPathComponent("Sources/DesignSystem")
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else {
                continue
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains("Coming Soon"), "Coming Soon in \(url.lastPathComponent)")
            #expect(!text.contains("\"Soon\""), "Soon label in \(url.lastPathComponent)")
        }
    }

    private func product(
        _ id: String,
        visible: Bool,
        enabled: Bool,
        locked: Bool = false
    ) -> FiveProductItem {
        FiveProductItem(
            id: id,
            name: id,
            shortDescription: id,
            tint: Color.five.productTintHr,
            isVisible: visible,
            isEnabled: enabled,
            isLocked: locked
        )
    }
}
