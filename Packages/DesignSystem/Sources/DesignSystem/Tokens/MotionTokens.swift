import SwiftUI

public enum FiveMotion {
    public static let tabSwitch = Animation.spring(response: 0.35, dampingFraction: 0.86)
    public static let barCompact = Animation.spring(response: 0.40, dampingFraction: 0.90)
    public static let sheetDetent = Animation.spring(response: 0.45, dampingFraction: 0.88)
    public static let glassPress = Animation.spring(response: 0.25, dampingFraction: 0.70)
    public static let glassPressScale: CGFloat = 0.96
    public static let contextMenuLiftScale: CGFloat = 1.03
    public static let dinaThinkingScale: CGFloat = 1.06
    public static let dinaThinkingDuration: Double = 1.6
    public static let streamDoneDuration: Double = 0.2
    public static let toastDuration: Double = 0.30
    public static let toastAutoDismiss: Double = 3.0
    public static let reduceMotionDuration: Double = 0.2

    public static var reduceMotionCrossfade: Animation {
        .easeInOut(duration: reduceMotionDuration)
    }

    /// Springs become a 0.2 s crossfade when Reduce Motion is on.
    public static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reduceMotionCrossfade : animation
    }
}

public extension View {
    func fiveAnimation(_ animation: Animation, value: some Equatable) -> some View {
        modifier(FiveMotionModifier(animation: animation, value: value))
    }
}

private struct FiveMotionModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(FiveMotion.resolved(animation, reduceMotion: reduceMotion), value: value)
    }
}
