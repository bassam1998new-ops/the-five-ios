import DesignSystem
import SwiftUI
import UIKit

/// A window above everything, sheets included, while the app is not in front.
@MainActor
final class PrivacyCover {
    private var window: UIWindow?

    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            if isVisible {
                show()
            } else {
                hide()
            }
        }
    }

    private func show() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.rootViewController = UIHostingController(rootView: PrivacyCoverView())
        window.isHidden = false
        self.window = window
    }

    private func hide() {
        window?.isHidden = true
        window = nil
    }
}

private struct PrivacyCoverView: View {
    var body: some View {
        FiveWebsiteWordmark(height: 25)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.five.canvas.ignoresSafeArea())
            .accessibilityHidden(true)
    }
}
