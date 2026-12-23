import DesignSystem
import Foundation
import SwiftUI

@main
struct AppShellApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            rootContent
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--foundations-gallery") {
            FoundationsGallery(
                appearance: galleryAppearance,
                arabic: ProcessInfo.processInfo.arguments.contains("--gallery-ar")
            )
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }

    #if DEBUG
    private var galleryAppearance: ColorScheme {
        ProcessInfo.processInfo.arguments.contains("--gallery-dark") ? .dark : .light
    }
    #endif
}
