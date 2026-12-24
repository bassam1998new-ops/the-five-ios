import CoreNetwork
import DesignSystem
import SwiftUI

struct SearchCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Search")
    }
}

/// A toolbar button that searches what this person may open. Draws nothing where search cannot work.
public struct HRSearchButton: View {
    private let context: HRFeatureContext
    @State private var isSearching = false

    public init(context: HRFeatureContext) {
        self.context = context
    }

    public var body: some View {
        if SearchModel.isAvailable(context) {
            Button {
                isSearching = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityLabel(SearchCopy(language: context.language).text("title"))
            .accessibilityIdentifier("hr-search")
            .sheet(isPresented: $isSearching) {
                SearchSheet(context: context)
            }
        }
    }
}
