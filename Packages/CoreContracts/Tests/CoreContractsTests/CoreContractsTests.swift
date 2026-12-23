import Testing
@testable import CoreContracts

struct CoreContractsTests {
    @Test func productIdentifiersAreStable() {
        #expect(ProductID.hr.rawValue == "hr")
        #expect(ProductID.workplace.rawValue == "workplace")
        #expect(ProductID.finance.rawValue == "finance")
        #expect(ProductID.allCases.count == 3)
    }

    @Test func routesCompareByProduct() {
        let hr = AppRoute.product(.hr)
        #expect(hr == .product(.hr))
        #expect(hr != .product(.workplace))
    }
}
