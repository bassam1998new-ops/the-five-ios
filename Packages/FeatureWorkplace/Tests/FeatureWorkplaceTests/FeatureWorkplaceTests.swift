import Testing
@testable import FeatureWorkplace

struct FeatureWorkplaceTests {
    @Test @MainActor func exposesPublicEntryView() {
        let view = FeatureWorkplaceRootView()
        #expect(String(describing: type(of: view)) == "FeatureWorkplaceRootView")
    }
}
