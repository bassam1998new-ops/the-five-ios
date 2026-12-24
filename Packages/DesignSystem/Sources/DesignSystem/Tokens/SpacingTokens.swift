import CoreGraphics

public extension CGFloat {
    // swiftlint:disable:next type_name
    enum five {
        public static let space4: CGFloat = 4
        public static let space8: CGFloat = 8
        public static let space12: CGFloat = 12
        public static let space16: CGFloat = 16
        public static let space20: CGFloat = 20
        public static let space24: CGFloat = 24
        public static let space32: CGFloat = 32
        public static let space40: CGFloat = 40

        public static let screenMargin: CGFloat = 20
        public static let hubMargin: CGFloat = 26
        public static let cardPadding: CGFloat = 18
        public static let sectionGap: CGFloat = 24
        public static let rowMinHeight: CGFloat = 56
        public static let rowSubtitleMinHeight: CGFloat = 64
        public static let hubGutter: CGFloat = 18

        public static let compactWidth: CGFloat = 375
        public static let compactMargin: CGFloat = 16
        public static let compactHubGutter: CGFloat = 14
        public static let compactTabItemWidth: CGFloat = 84

        public static let standardWidth: CGFloat = 393
        public static let proMaxWidth: CGFloat = 430
        public static let iPadContentMaxWidth: CGFloat = 720

        public static let bottomBarBottom: CGFloat = 26
        public static let bottomBarHeight: CGFloat = 68
        public static let scrollBottomInset: CGFloat = 110
        public static let searchComposerHeight: CGFloat = 64
        public static let scrollBottomInsetWithSearch: CGFloat = 174
        public static let topChromeFromTop: CGFloat = 66
        public static let minTapTarget: CGFloat = 44
    }
}

public enum FiveSpacing {
    public static let scale: [CGFloat] = [4, 8, 12, 16, 20, 24, 32, 40]

    public static func isOnGrid(_ value: CGFloat) -> Bool {
        value.truncatingRemainder(dividingBy: 4) == 0
    }
}
