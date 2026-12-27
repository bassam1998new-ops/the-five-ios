import CoreNetwork
import DesignSystem
import SwiftUI

struct SearchCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Search")
    }
}

/// A toolbar button that searches what this person may open. The shell shows it where search can work.
public struct HRSearchButton: View {
    private let context: HRFeatureContext
    private let dossier: PersonDossierAdmission?
    @State private var isSearching = false

    public init(context: HRFeatureContext, dossier: PersonDossierAdmission? = nil) {
        self.context = context
        self.dossier = dossier
    }

    public var body: some View {
        Button {
            isSearching = true
        } label: {
            Image(systemName: "magnifyingglass")
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityLabel(SearchCopy(language: context.language).text("title"))
        .accessibilityIdentifier("hr-search")
        .sheet(isPresented: $isSearching) {
            SearchSheet(context: context, dossier: dossier)
                .id(dossier?.id ?? context.scope.generation)
        }
    }
}
