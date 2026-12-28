import SwiftUI

/// A small coloured square with a white symbol, as in the iPhone's own Settings.
public struct FiveIconTile: View {
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 30
    private let systemName: String
    private let tint: Color

    public init(systemName: String, tint: Color) {
        self.systemName = systemName
        self.tint = tint
    }

    public var body: some View {
        // Capped, so the largest text sizes leave room for the words.
        let side = min(side, 44)
        FiveSymbolImage(name: systemName)
            .font(.system(size: side * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(tint, in: FiveRadius.continuous(side * 0.24))
    }
}

/// A row title behind its tile. Use it in lists that lead to other pages.
public struct FiveTileLabel: View {
    private let title: String
    private let systemName: String
    private let tint: Color

    public init(_ title: String, systemName: String, tint: Color) {
        self.title = title
        self.systemName = systemName
        self.tint = tint
    }

    public var body: some View {
        Label {
            Text(title)
                .foregroundStyle(Color.five.ink)
        } icon: {
            FiveIconTile(systemName: systemName, tint: tint)
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
    }
}
