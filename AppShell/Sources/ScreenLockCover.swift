import DesignSystem
import SwiftUI
import UIKit

/// The lock in its own window, above pages, sheets and dialogs. What is under it stays as it was.
@MainActor
final class ScreenLockCover {
    private var window: UIWindow?
    private weak var covered: UIWindow?

    func show(_ isLocked: Bool, model: AppModel) {
        guard isLocked else {
            guard let shown = window else { return }
            shown.isHidden = true
            window = nil
            covered?.makeKey()
            return
        }
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else { return }
        covered = scene.windows.first { $0.isKeyWindow }
        // Puts the keyboard away; the typed text stays in its field.
        scene.windows.forEach { $0.endEditing(true) }
        let window = UIWindow(windowScene: scene)
        // One step above the privacy cover, which the system's own check would otherwise bring over it.
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: ScreenLockView(model: model))
        window.makeKeyAndVisible()
        self.window = window
    }
}
