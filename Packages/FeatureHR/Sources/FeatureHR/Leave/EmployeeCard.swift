import CoreContracts
import DesignSystem
import SwiftUI

/// A titled block on the employee pages.
struct EmployeeCard<Content: View>: View {
    var title: String?
    /// The page this card belongs to. Its icon stands before the title.
    var page: HRSpaceDestination?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            if let title {
                HStack(spacing: CGFloat.five.space12) {
                    if let page {
                        FiveIconTile(systemName: page.entry.symbol, tint: page.tint)
                    }
                    Text(title)
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.ink)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            content
        }
        .padding(CGFloat.five.space16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.groupedCard))
    }
}

struct EmployeeNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
