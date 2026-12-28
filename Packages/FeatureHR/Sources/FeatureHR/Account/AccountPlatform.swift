import SwiftUI

/// A modifier that exists only on iOS; the package also builds for macOS.
extension View {
    func accountInlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
