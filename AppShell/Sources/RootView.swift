import SwiftUI

struct RootView: View {
    @State private var model = AppShellModel()

    var body: some View {
        Text(model.title)
            .accessibilityAddTraits(.isHeader)
    }
}
