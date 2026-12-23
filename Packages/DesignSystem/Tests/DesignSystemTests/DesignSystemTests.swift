import Testing
import SwiftUI
@testable import DesignSystem

struct DesignSystemTests {
    @Test @MainActor func screenContainerBuilds() {
        let container = ScreenContainer {
            Text("The Five")
        }
        #expect(String(describing: type(of: container)).contains("ScreenContainer"))
    }
}
