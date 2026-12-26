import CoreNetwork
import DesignSystem
import SwiftUI

/// The rows of a loaded value inside a `List`, keeping each one its own row. Loading and failures
/// without a value use the shared state view; a failed refresh says the rows may be old.
struct RecordRows<Value: Sendable, Content: View>: View {
    let load: LiveLoad<Value>
    let language: FiveAppLanguage
    let retry: () async -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        if let value = load.value {
            if let problem = load.problem {
                Label(LiveCopy.stale(problem, language: language), systemImage: "exclamationmark.circle")
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("live-stale")
            }
            content(value)
        } else {
            LiveStateView(load, language: language, retry: retry) { _ in EmptyView() }
        }
    }
}

/// Previous and next buttons around the current period.
struct PeriodStepper: View {
    let title: String
    let previous: String
    let next: String
    let canNext: Bool
    let identifier: String
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: CGFloat.five.space8) {
            button(previous, symbol: "chevron.backward", delta: -1)
            Spacer(minLength: 0)
            Text(title)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("\(identifier)-title")
            Spacer(minLength: 0)
            button(next, symbol: "chevron.forward", delta: 1)
                .disabled(!canNext)
        }
    }

    private func button(_ label: String, symbol: String, delta: Int) -> some View {
        Button {
            move(delta)
        } label: {
            Image(systemName: symbol)
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityIdentifier("\(identifier)-\(delta < 0 ? "previous" : "next")")
    }
}
