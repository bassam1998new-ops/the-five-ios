import DesignSystem
import FeatureHR
import Foundation
import SwiftUI
import UIKit

@main
struct AppShellApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var model: AppModel?

    init() {
        // A pay table left behind when the app was stopped mid-share must not outlive that run.
        PayrollExportFile.remove()
        #if DEBUG
        if PreviewLaunch.isRequested {
            let arabic = Self.argumentValue("--locale")?.lowercased().hasPrefix("ar") == true
            _model = State(initialValue: PreviewLaunch.model(language: arabic ? .arabic : .english))
            return
        }
        #endif
        _model = State(initialValue: AppEnvironment.live())
    }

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
                initialComposerDraft: Self.argumentValue("--gallery-draft") ?? ""
            )
        } else if ProcessInfo.processInfo.arguments.contains("--foundations-gallery") {
            FoundationsGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic
            )
        } else if PreviewLaunch.isRequested {
            RootView(model: model, isPreview: true)
        } else {
            RootView(model: model)
        }
        #else
        RootView(model: model)
        #endif
    }

    #if DEBUG
    private var galleryAppearance: ColorScheme {
        if let value = Self.argumentValue("--appearance") {
            return value == "dark" ? .dark : .light
        }
        return ProcessInfo.processInfo.arguments.contains("--gallery-dark") ? .dark : .light
    }

    private var galleryArabic: Bool {
        if let value = Self.argumentValue("--locale") {
            return value.lowercased().hasPrefix("ar")
        }
        return ProcessInfo.processInfo.arguments.contains("--gallery-ar")
    }

    private var gallerySection: ComponentsGallerySection {
        Self.argumentValue("--gallery-section").flatMap(ComponentsGallerySection.init(rawValue:)) ?? .overview
    }

    private static func argumentValue(_ flag: String) -> String? {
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
