import CoreGraphics
import SwiftUI

public enum FiveRadius {
    public static let chip: CGFloat = 12
    public static let row: CGFloat = 18
    public static let card: CGFloat = 24
    public static let groupedCard: CGFloat = 26
    public static let notes: CGFloat = 26
    public static let sheetCard: CGFloat = 28
    public static let menu: CGFloat = 30
    public static let menuRow: CGFloat = 22
    public static let sheetTop: CGFloat = 44
    public static let concentricMinimum: CGFloat = 8

    /// Inner radius for nested continuous corners. Never below 8 pt.
    public static func innerRadius(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(concentricMinimum, outer - padding)
    }

    public static func continuous(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}
