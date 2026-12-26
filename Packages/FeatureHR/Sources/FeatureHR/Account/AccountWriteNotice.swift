import CoreNetwork
import DesignSystem
import SwiftUI

/// Account writes must recheck current authority before replaying a pending key.
struct AccountWriteNotice<Draft: Equatable & Sendable, Receipt: Sendable>: View {
    let write: SafeWrite<Draft, Receipt>
    let language: FiveAppLanguage
    let disabled: Bool
    let check: @MainActor () async -> Void

    var body: some View {
        switch write.phase {
        case .idle, .sending, .confirmed, .savedEarlier:
            EmptyView()
        case let .refused(problem):
            Text(problem.message ?? LiveCopy.title(problem, language: language))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.destructive)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("write-refused")
        case let .unconfirmed(problem):
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(LiveCopy.text("live.unconfirmed.title", language))
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("write-unconfirmed")
                Text(problem.kind == .unreachable
                    ? LiveCopy.text("live.unconfirmed.detail", language)
                    : problem.message ?? LiveCopy.text("live.unconfirmed.detail", language))
                    .font(Font.five.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(LiveCopy.text("live.unconfirmed.check", language)) {
                    Task { await check() }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(disabled)
                .accessibilityIdentifier("write-check")
            }
        }
    }
}
