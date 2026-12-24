import CoreContracts
import SwiftUI

/// The one list of pages that exist. A page missing from `implemented` never becomes a tab, a row or
/// a link, whatever the person's permissions are.
@MainActor
public enum HRFeaturePages {
    public static let implemented: Set<HRSpaceDestination> = [
    ]

    @ViewBuilder
    public static func page(_ destination: HRSpaceDestination, context: HRFeatureContext) -> some View {
        switch destination {
        default:
            EmptyView()
        }
    }
}
