import CoreAuth
import CoreNetwork
import DesignSystem
import SwiftUI

struct AuthPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension AuthWorkflowFailure {
    var localizationKey: String {
        switch self {
        case .invalidCredentials: "auth.invalidCredentials"
        case .invalidCode: "auth.invalidCode"
        case .accessDenied: "auth.accessDenied"
        case .validation: "auth.validation"
        case .rateLimited: "auth.rateLimited"
        case .updateRequired: "auth.updateRequired"
        case .unavailable: "auth.unavailable"
        }
    }
}

struct AuthHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(title)
                .font(Font.five.screenTitle)
                .foregroundStyle(Color.five.ink)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(Font.five.body)
                .foregroundStyle(Color.five.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension AuthMFAFactor {
    func label(index: Int, fallback: String) -> String {
        if let friendlyName, !friendlyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(friendlyName.prefix(160))
        }
        return "\(fallback) \(index + 1)"
    }
}

extension SessionRefusal {
    var titleKey: String {
        switch self {
        case .workspaceSuspended: "auth.refused.suspended.title"
        case .workspaceDenied: "auth.refused.denied.title"
        case .signupIncomplete: "auth.refused.signup.title"
        case .updateRequired: "config.updateRequiredTitle"
        }
    }

    var detailKey: String {
        switch self {
        case .workspaceSuspended: "auth.refused.suspended.detail"
        case .workspaceDenied: "auth.refused.denied.detail"
        case .signupIncomplete: "auth.refused.signup.detail"
        case .updateRequired: "config.updateRequiredDetail"
        }
    }
}

/// The public pages with the full text a person is asked to accept.
struct AuthTermsLinks: View {
    let arabic: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            link("auth.terms.read", "https://thefive.space/company/terms", id: "auth-terms-link")
            link("auth.terms.privacy", "https://thefive.space/company/privacy", id: "auth-privacy-link")
        }
    }

    @ViewBuilder
    private func link(_ key: String, _ address: String, id: String) -> some View {
        if let url = URL(string: address) {
            Link(FiveLocalization.text(key, language: arabic ? .arabic : .english), destination: url)
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(Color.five.ink)
                .underline()
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier(id)
        }
    }
}

/// The server still lets a person in a suspended workspace delete their own account. No other
/// refusal does, so nothing is drawn for them.
struct AuthDeleteAccountButton: View {
    let reason: SessionRefusal
    let arabic: Bool
    let isBusy: Bool
    let action: (@MainActor () -> Void)?

    var body: some View {
        if reason == .workspaceSuspended, let action {
            Button(role: .destructive, action: action) {
                Text(FiveLocalization.text("auth.deleteAccount", language: arabic ? .arabic : .english))
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.destructive)
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityIdentifier("auth-delete-account")
        }
    }
}
