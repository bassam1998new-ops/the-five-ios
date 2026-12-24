import SwiftUI

public enum DinaOrbSize: Sendable {
    case tab
    case inline
    case voice

    public var points: CGFloat {
        switch self {
        case .tab:
            24
        case .inline:
            32
        case .voice:
            250
        }
    }
}

public struct DinaOrb: View {
    private let size: DinaOrbSize
    private let thinking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    public init(size: DinaOrbSize = .inline, thinking: Bool = false) {
        self.size = size
        self.thinking = thinking
    }

    public var body: some View {
        Circle()
            .fill(orbGradient)
            .overlay {
                Circle()
                    .strokeBorder(Color.five.surface.opacity(0.7), lineWidth: size == .voice ? 2 : 1)
            }
            .frame(width: size.points, height: size.points)
            .scaleEffect(scale)
            .shadow(color: Color.five.brandMark.opacity(thinking ? 0.18 : 0.08), radius: thinking ? 14 : 6)
            .accessibilityHidden(true)
            .onAppear {
                startPulseIfNeeded()
            }
            .onChange(of: thinking) { _, _ in
                startPulseIfNeeded()
            }
            .onChange(of: reduceMotion) { _, _ in
                startPulseIfNeeded()
            }
    }

    private var orbGradient: RadialGradient {
        RadialGradient(
            colors: [
                Color.five.surface,
                Color.five.brandMark.opacity(0.35),
                Color.five.brandMark,
            ],
            center: .topLeading,
            startRadius: 1,
            endRadius: size.points
        )
    }

    private var scale: CGFloat {
        guard thinking, !reduceMotion else {
            return 1
        }
        return pulsing ? FiveMotion.dinaThinkingScale : 1
    }

    private func startPulseIfNeeded() {
        guard thinking, !reduceMotion else {
            pulsing = false
            return
        }
        withAnimation(
            .easeInOut(duration: FiveMotion.dinaThinkingDuration).repeatForever(autoreverses: true)
        ) {
            pulsing = true
        }
    }
}
