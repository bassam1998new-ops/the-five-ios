import SwiftUI

public struct MotionCurve: Sendable, Equatable {
    public let x1: Double
    public let y1: Double
    public let x2: Double
    public let y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }
}

public struct MotionTokens: Sendable, Equatable {
    public var quickMs: Int
    public var flowMs: Int
    public var panelMs: Int
    public var stepStaggerMs: Int
    public var switchToggleMs: Int
    public var segmentedGlideMs: Int
    public var buttonShakeMs: Int
    public var skeletonPulseMs: Int
    public var toastDurationMs: Int
    public var riseOffset: CGFloat
    public var pressScale: Double
    public var buttonPressScale: Double
    public var easeStandard: MotionCurve
    public var easeSpring: MotionCurve
    public var easePulse: MotionCurve
    public var easeSwitch: MotionCurve
    public var easeShake: MotionCurve
    public var isReducedMotion: Bool

    public static let standard = MotionTokens(
        quickMs: 180,
        flowMs: 510,
        panelMs: 600,
        stepStaggerMs: 85,
        switchToggleMs: 200,
        segmentedGlideMs: 460,
        buttonShakeMs: 360,
        skeletonPulseMs: 2000,
        toastDurationMs: 4000,
        riseOffset: 8,
        pressScale: 0.97,
        buttonPressScale: 0.95,
        easeStandard: MotionCurve(x1: 0.22, y1: 1, x2: 0.36, y2: 1),
        easeSpring: MotionCurve(x1: 0.3, y1: 1.25, x2: 0.5, y2: 1),
        easePulse: MotionCurve(x1: 0.4, y1: 0, x2: 0.6, y2: 1),
        easeSwitch: MotionCurve(x1: 0.2, y1: 0.8, x2: 0.2, y2: 1),
        easeShake: MotionCurve(x1: 0.36, y1: 0.07, x2: 0.19, y2: 0.97),
        isReducedMotion: false
    )

    public static let reduced = MotionTokens(
        quickMs: 1,
        flowMs: 1,
        panelMs: 1,
        stepStaggerMs: 0,
        switchToggleMs: 1,
        segmentedGlideMs: 1,
        buttonShakeMs: 1,
        skeletonPulseMs: 0,
        toastDurationMs: 4000,
        riseOffset: 0,
        pressScale: 1,
        buttonPressScale: 1,
        easeStandard: MotionCurve(x1: 0.22, y1: 1, x2: 0.36, y2: 1),
        easeSpring: MotionCurve(x1: 0.3, y1: 1.25, x2: 0.5, y2: 1),
        easePulse: MotionCurve(x1: 0.4, y1: 0, x2: 0.6, y2: 1),
        easeSwitch: MotionCurve(x1: 0.2, y1: 0.8, x2: 0.2, y2: 1),
        easeShake: MotionCurve(x1: 0.36, y1: 0.07, x2: 0.19, y2: 0.97),
        isReducedMotion: true
    )

    public static func resolved(reduceMotion: Bool) -> MotionTokens {
        reduceMotion ? .reduced : .standard
    }

    public func animation(milliseconds: Int, curve: MotionCurve) -> Animation {
        let duration = Double(isReducedMotion ? min(milliseconds, 1) : milliseconds) / 1000
        return .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: duration)
    }

    public var quickAnimation: Animation {
        animation(milliseconds: quickMs, curve: easeStandard)
    }
}
