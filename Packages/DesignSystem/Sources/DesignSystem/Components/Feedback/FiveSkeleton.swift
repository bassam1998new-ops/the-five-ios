import SwiftUI

public struct FiveSkeleton: View {
    private let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    public init(height: CGFloat = 16) {
        self.height = height
    }

    public var body: some View {
        FiveRadius.continuous(FiveRadius.chip)
            .fill(Color.five.grouped)
            .frame(maxWidth: .infinity, minHeight: height)
            .overlay {
                if !reduceMotion {
                    LinearGradient(
                        colors: [
                            Color.five.grouped,
                            Color.five.surface,
                            Color.five.grouped,
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .offset(x: phase * 180)
                    .mask(FiveRadius.continuous(FiveRadius.chip))
                }
            }
            .onAppear {
                guard !reduceMotion else {
                    return
                }
                withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
            .accessibilityHidden(true)
    }
}

public struct FiveSkeletonGroup: View {
    private let loadingLabel: String

    public init(loadingLabel: String = "Loading") {
        self.loadingLabel = loadingLabel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            FiveSkeleton(height: 20)
            FiveSkeleton(height: 16)
            FiveSkeleton(height: 16)
            FiveSkeleton(height: 56)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loadingLabel)
    }
}
