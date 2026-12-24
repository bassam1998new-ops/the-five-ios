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
        if ProcessInfo.processInfo.arguments.contains("--components-gallery") {
            ComponentsGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic,
                section: gallerySection,
                initialComposerDraft: argumentValue("--gallery-draft") ?? ""
            )
        } else if ProcessInfo.processInfo.arguments.contains("--foundations-gallery") {
            FoundationsGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic
            )
        } else if ProcessInfo.processInfo.arguments.contains("--hr-space-journey-fixture") {
            RootView(model: .hrSpaceJourneyFixture(language: galleryArabic ? .arabic : .english))
                .preferredColorScheme(galleryAppearance)
        } else if ProcessInfo.processInfo.arguments.contains("--employee-journey-fixture") {
            RootView(model: .employeeJourneyFixture(language: galleryArabic ? .arabic : .english))
                .preferredColorScheme(galleryAppearance)
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }

    #if DEBUG
    private var galleryAppearance: ColorScheme {
        if let value = argumentValue("--appearance") {
            return value == "dark" ? .dark : .light
        }
        return ProcessInfo.processInfo.arguments.contains("--gallery-dark") ? .dark : .light
    }

    private var galleryArabic: Bool {
        if let value = argumentValue("--locale") {
            return value.lowercased().hasPrefix("ar")
        }
        return ProcessInfo.processInfo.arguments.contains("--gallery-ar")
    }

    private var gallerySection: ComponentsGallerySection {
        argumentValue("--gallery-section").flatMap(ComponentsGallerySection.init(rawValue:)) ?? .overview
    }

    private func argumentValue(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag) else {
            return nil
        }
        let next = arguments.index(after: index)
        guard next < arguments.endIndex else {
            return nil
        }
        return arguments[next]
    }
    #endif
}
