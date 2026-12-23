import Testing
@testable import FeatureHR

struct FeatureHRTests {
    @Test @MainActor func exposesPublicEntryView() {
        let view = FeatureHRRootView()
        #expect(String(describing: type(of: view)) == "FeatureHRRootView")
    }
}
