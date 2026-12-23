import DesignSystem
import SwiftUI

struct RootView: View {
    @State private var model = AppShellModel()

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("--token-gallery-ar") {
            TokenGalleryView(language: .arabic)
        } else if ProcessInfo.processInfo.arguments.contains("--token-gallery-en") {
            TokenGalleryView(language: .english)
        } else {
            Text(model.title)
                .accessibilityAddTraits(.isHeader)
        }
    }
}
