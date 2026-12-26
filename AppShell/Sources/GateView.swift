import CoreNetwork
import DesignSystem
import SwiftUI

/// The app cannot open right now: no answer from the server, maintenance, or a version that is too old.
struct GateView: View {
    let gate: MobileLaunchGate
    let language: FiveAppLanguage
    var isChecking = false
    var retry: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                FiveWebsiteWordmark(height: 25)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: symbol)
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                    .padding(.top, CGFloat.five.space32)
                Text(title)
                    .font(Font.five.headline)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("app-availability-title")
                Text(detail)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .multilineTextAlignment(.center)
                action
            }
            .padding(CGFloat.five.screenMargin)
        }
        .foregroundStyle(Color.five.ink)
        .background(Color.five.canvas.ignoresSafeArea())
    }

    @ViewBuilder
    private var action: some View {
        if case let .updateRequired(url, _) = gate {
            Link(copy("gate.update.action"), destination: url)
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("app-update")
        } else if isChecking {
            ProgressView()
                .frame(minHeight: CGFloat.five.minTapTarget)
        } else if let retry {
            Button(copy("live.retry"), action: retry)
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("app-retry")
        }
    }

    private var symbol: String {
        switch gate {
        case .maintenance: "wrench.and.screwdriver"
        case .updateRequired: "arrow.down.circle"
        default: "wifi.exclamationmark"
        }
    }

    private var title: String {
        switch gate {
        case let .maintenance(title, _): title.text(arabic: language == .arabic)
        case .updateRequired: copy("gate.update.title")
        default: copy("gate.unavailable.title")
        }
    }

    private var detail: String {
        switch gate {
        case let .maintenance(_, body): body.text(arabic: language == .arabic)
        case .updateRequired: copy("gate.update.detail")
        default: copy("gate.unavailable.detail")
        }
    }

    private func copy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Workspace")
    }
}

/// Signed in, but the server has not confirmed what this person may open.
struct AccessUnverifiedView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: CGFloat.five.space16) {
            FiveWebsiteWordmark(product: .hr, height: 24)
            Text(copy("access.unverified.title"))
                .font(Font.five.headline)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("access-unverified")
            Text(copy("access.unverified.detail"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .multilineTextAlignment(.center)
            Button(copy("live.retry")) {
                Task { await model.confirmAccess() }
            }
            .font(Font.five.button)
            .frame(minHeight: CGFloat.five.minTapTarget)
            Button(copy("access.signOut"), role: .destructive) { model.signOut() }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("shell-sign-out")
        }
        .foregroundStyle(Color.five.ink)
        .padding(CGFloat.five.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.five.canvas.ignoresSafeArea())
    }

    private func copy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: model.language, table: "Workspace")
    }
}
