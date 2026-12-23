import Testing
@testable import FeatureFinance

struct FeatureFinanceTests {
    @Test @MainActor func exposesPublicEntryView() {
        let view = FeatureFinanceRootView()
        #expect(String(describing: type(of: view)) == "FeatureFinanceRootView")
    }
}
