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
        if let group = argumentValue("--component-group") {
            takeoverGallery(group: group)
        } else if ProcessInfo.processInfo.arguments.contains("--components-gallery") {
            ComponentsGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic,
                section: gallerySection
            )
        } else if ProcessInfo.processInfo.arguments.contains("--foundations-gallery") {
            FoundationsGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic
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

    @ViewBuilder
    private func takeoverGallery(group: String) -> some View {
        let scenario = argumentValue("--component-scenario") ?? ""
        switch group {
        case "journey":
            TakeoverJourneyGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic,
                start: TakeoverJourneyStart(rawValue: scenario) ?? .signedOut
            )
        case "auth":
            TakeoverAuthGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic,
                scenario: TakeoverAuthGallery.Scenario(rawValue: scenario) ?? .signIn
            )
        case "lists":
            TakeoverListsGallery(
                appearance: galleryAppearance,
                arabic: galleryArabic,
                screen: TakeoverListsScreen(rawValue: scenario) ?? .leave
            )
        case "forms":
            TakeoverFormsGallery(appearance: galleryAppearance, arabic: galleryArabic)
        case "states":
            takeoverScroll {
                TakeoverStatesGallery(
                    arabic: galleryArabic,
                    scenario: TakeoverStatesGallery.Scenario(rawValue: scenario) ?? .truthfulTotals
                )
            }
        case "overlays":
            takeoverScroll {
                TakeoverOverlaysGallery(
                    arabic: galleryArabic,
                    scenario: TakeoverOverlaysGallery.Scenario(rawValue: scenario) ?? .ready
                )
            }
        default:
            Text("Unknown synthetic component group")
        }
    }

    private func takeoverScroll(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            content()
                .padding(.horizontal, CGFloat.five.screenMargin)
                .padding(.vertical, CGFloat.five.space24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.five.canvas.ignoresSafeArea())
        .environment(\.layoutDirection, galleryArabic ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: galleryArabic ? "ar_SA" : "en_US"))
        .preferredColorScheme(galleryAppearance)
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
