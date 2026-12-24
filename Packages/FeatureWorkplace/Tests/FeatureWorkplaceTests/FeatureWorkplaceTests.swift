@testable import FeatureWorkplace
import Testing

struct FeatureWorkplaceTests {
    @Test @MainActor func exposesPublicEntryView() {
        let view = FeatureWorkplaceRootView()
        #expect(String(describing: type(of: view)) == "FeatureWorkplaceRootView")
    }
}
