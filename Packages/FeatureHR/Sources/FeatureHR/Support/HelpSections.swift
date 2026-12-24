import DesignSystem
import SwiftUI

/// Help and product updates for a page that lists account things. Each row needs its server feature.
public struct HRHelpSections: View {
    private let context: HRFeatureContext

    public init(context: HRFeatureContext) {
        self.context = context
    }

    public var body: some View {
        let support = WorkCopy(language: context.language, table: "Support")
        let notes = WorkCopy(language: context.language, table: "ReleaseNotes")
        if context.features.contains("support") || context.features.contains("release_notes") {
            Section {
                if context.features.contains("support") {
                    NavigationLink(support("title")) {
                        SupportPage(context: context)
                            .navigationTitle(support("title"))
                    }
                    .accessibilityIdentifier("help-support")
                }
                if context.features.contains("release_notes") {
                    NavigationLink(notes("title")) {
                        ReleaseNotesPage(context: context)
                            .navigationTitle(notes("title"))
                    }
                    .accessibilityIdentifier("help-release-notes")
                }
            }
        }
    }
}
