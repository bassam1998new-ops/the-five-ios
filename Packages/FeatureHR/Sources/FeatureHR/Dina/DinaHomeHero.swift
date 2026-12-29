import DesignSystem
import SwiftUI

struct DinaHomeHero: View {
    let copy: DinaCopy
    let compact: Bool
    let canChooseStarter: Bool
    let choose: (DinaStarter) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pose = 0
    @ScaledMetric(relativeTo: .title) private var headline: CGFloat = 29
    @ScaledMetric(relativeTo: .title2) private var compactHeadline: CGFloat = 24

    private var images: [DinaHomeIllustration.Pose] { DinaHomeIllustration.Pose.allCases }

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 6) {
                DinaHomeIllustration(images[pose], size: compact ? 76 : 150)
                    .id(pose)
                    .transition(.opacity)
                Text(copy("hero.\(images[pose].rawValue)"))
                    .font(.system(size: compact ? compactHeadline : headline, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: compact ? 50 : 84)
                    // Match the web V180's stable semantic greeting; rotating decorative greetings
                    // are not live announcements. Reduce Motion stays on Wave.
                    .accessibilityLabel(copy("hero.dinaV180Wave"))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("dina-chat-empty")
            }
            VStack(spacing: 10) {
                ForEach(DinaStarter.allCases, id: \.self) { starter in
                    starterRow(starter)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, compact ? 12 : 22)
        }
        .frame(maxWidth: .infinity)
        .task(id: reduceMotion) {
            pose = 0
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.32)) {
                    pose = (pose + 1) % images.count
                }
            }
        }
    }

    private func starterRow(_ starter: DinaStarter) -> some View {
        Button { choose(starter) } label: {
            HStack(spacing: 12) {
                Image(systemName: starter.symbol)
                    .font(.body.weight(.medium))
                    .accessibilityHidden(true)
                Text(copy(starter.labelKey))
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 52)
            .background(Color.five.surface, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color.five.hairline, lineWidth: 1))
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(.plain)
        .disabled(!canChooseStarter)
        .accessibilityIdentifier("dina-starter-\(starter.rawValue)")
    }
}
