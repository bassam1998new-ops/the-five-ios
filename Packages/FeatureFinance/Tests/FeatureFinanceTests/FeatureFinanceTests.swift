@testable import FeatureFinance
import Testing

struct FeatureFinanceTests {
    @Test @MainActor func exposesPublicEntryView() {
        let view = FeatureFinanceRootView()
        #expect(String(describing: type(of: view)) == "FeatureFinanceRootView")
    }
}
