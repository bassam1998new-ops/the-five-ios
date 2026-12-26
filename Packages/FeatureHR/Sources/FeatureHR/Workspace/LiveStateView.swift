import CoreNetwork
import DesignSystem
import SwiftUI

/// Shows one loaded value, or honestly why it is not there. Every page uses this instead of its own
/// loading, error and access screens.
public struct LiveStateView<Value: Sendable, Content: View>: View {
    private let load: LiveLoad<Value>
    private let language: FiveAppLanguage
    private let retry: () async -> Void
    private let content: (Value) -> Content

    public init(
        _ load: LiveLoad<Value>, language: FiveAppLanguage, retry: @escaping () async -> Void,
        @ViewBuilder content: @escaping (Value) -> Content
    ) {
        self.load = load
        self.language = language
        self.retry = retry
        self.content = content
    }

    public var body: some View {
        if let value = load.value {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                if let problem = load.problem {
                    staleNotice(problem)
                }
                content(value)
            }
        } else if let problem = load.problem {
            LiveProblemView(problem: problem, language: language, retry: retry)
        } else {
            ProgressView(FiveLocalization.text("common.loading", language: language))
                .frame(maxWidth: .infinity, minHeight: 160)
                .accessibilityIdentifier("live-loading")
        }
    }

    private func staleNotice(_ problem: APIProblem) -> some View {
        Label(LiveCopy.stale(problem, language: language), systemImage: "exclamationmark.circle")
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("live-stale")
    }
}

/// A whole page or section that has nothing to show, with the reason and a way forward.
public struct LiveProblemView: View {
    private let problem: APIProblem
    private let language: FiveAppLanguage
    private let retry: () async -> Void

    public init(problem: APIProblem, language: FiveAppLanguage, retry: @escaping () async -> Void) {
        self.problem = problem
        self.language = language
        self.retry = retry
    }

    public var body: some View {
        VStack(spacing: CGFloat.five.space12) {
            Image(systemName: problem.kind == .denied ? "lock" : "exclamationmark.circle")
                .font(.largeTitle)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            Text(LiveCopy.title(problem, language: language))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("live-problem")
            if let detail = LiveCopy.detail(problem, language: language) {
                Text(detail)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            if LiveCopy.canRetry(problem) {
                Button(LiveCopy.retry(language)) {
                    Task { await retry() }
                }
                .font(Font.five.button)
                .foregroundStyle(Color.five.ink)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("live-retry")
            }
        }
        .padding(CGFloat.five.space20)
        .frame(maxWidth: .infinity, minHeight: 160)
    }
}

/// The result of a change, under its button: refused with the reason, or not confirmed with a check.
public struct LiveWriteNotice<Draft: Equatable & Sendable, Receipt: Sendable>: View {
    private let write: SafeWrite<Draft, Receipt>
    private let language: FiveAppLanguage
    private let onConfirmed: (Receipt?) -> Void

    public init(
        _ write: SafeWrite<Draft, Receipt>, language: FiveAppLanguage, onConfirmed: @escaping (Receipt?) -> Void
    ) {
        self.write = write
        self.language = language
        self.onConfirmed = onConfirmed
    }

    public var body: some View {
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
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("write-unconfirmed")
                Text(problem.kind == .unreachable
                    ? LiveCopy.text("live.unconfirmed.detail", language)
                    : problem.message ?? LiveCopy.text("live.unconfirmed.detail", language))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(LiveCopy.text("live.unconfirmed.check", language)) {
                    Task {
                        let receipt = await write.retry()
                        // Nil receipt with a saved change means the server no longer has the details.
                        if write.isSaved {
                            onConfirmed(receipt)
                        }
                    }
                }
                .font(Font.five.button)
                .foregroundStyle(Color.five.ink)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("write-check")
            }
        }
    }
}

enum LiveCopy {
    static func text(_ key: String, _ language: FiveAppLanguage) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Workspace")
    }

    static func retry(_ language: FiveAppLanguage) -> String {
        text("live.retry", language)
    }

    static func title(_ problem: APIProblem, language: FiveAppLanguage) -> String {
        switch problem.kind {
        case .denied: text("live.denied.title", language)
        case .notAvailable: text("live.notAvailable.title", language)
        case .notFound: text("live.notFound.title", language)
        case .updateRequired: text("live.update.title", language)
        default: text("live.failed.title", language)
        }
    }

    static func detail(_ problem: APIProblem, language: FiveAppLanguage) -> String? {
        switch problem.kind {
        case .denied: text("live.denied.detail", language)
        case .notAvailable: text("live.notAvailable.detail", language)
        case .unreachable: problem.message ?? text("live.failed.detail", language)
        default: problem.message
        }
    }

    static func stale(_ problem: APIProblem, language: FiveAppLanguage) -> String {
        text("live.stale", language)
    }

    static func canRetry(_ problem: APIProblem) -> Bool {
        switch problem.kind {
        case .denied, .notAvailable, .updateRequired: false
        default: true
        }
    }
}
