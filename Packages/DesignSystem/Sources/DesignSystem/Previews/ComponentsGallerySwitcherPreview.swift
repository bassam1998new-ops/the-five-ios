#if DEBUG
import SwiftUI

/// Read-only context for the product-selection fixture. No live navigation or entitlement lookups.
struct ComponentsGallerySwitcherPreview: View {
    let current: FiveProductItem?
    let currentTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space24) {
            Divider()
            if let current {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    Text(currentTitle)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(current.name)
                        .font(Font.five.largeTitle)
                        .foregroundStyle(Color.five.ink)
                    Text(current.shortDescription)
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .accessibilityElement(children: .contain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
