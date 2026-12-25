import CoreAuth
import CoreNetwork
import DesignSystem
import SwiftUI

/// Auth owns only signed-out/gated screens. The shell observes the session owner's current state.
@MainActor
public struct AuthFeatureView: View {
    private let model: AuthFeatureModel
    private let arabic: Bool
    private let onLanguageChange: (Bool) -> Void
    private let onSessionChanged: (SessionState) -> Void
    private let sessionSignal: SessionState?
    private let onDeleteAccount: (@MainActor () -> Void)?

    @FocusState private var focusedField: FiveAuthFocus?
    @AccessibilityFocusState private var errorFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    public init(
        model: AuthFeatureModel,
        arabic: Bool,
        onLanguageChange: @escaping (Bool) -> Void,
        onSessionChanged: @escaping (SessionState) -> Void,
        sessionSignal: SessionState? = nil,
        onDeleteAccount: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        self.arabic = arabic
        self.onLanguageChange = onLanguageChange
        self.onSessionChanged = onSessionChanged
        self.sessionSignal = sessionSignal
        self.onDeleteAccount = onDeleteAccount
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space20) {
                header
                content
            }
            .padding(.horizontal, CGFloat.five.screenMargin)
            .padding(.vertical, CGFloat.five.space16)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.five.canvas.ignoresSafeArea())
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: arabic ? "ar_SA" : "en_US"))
        .task(id: sessionSignal) {
            await informShell(model.synchronizeSession())
        }
        .onChange(of: focusedField) { previous, next in
            if previous == .email, next != .email, !model.email.isEmpty {
                model.validateEmail()
            }
        }
        .onChange(of: model.step) { _, step in
            if step == .mfa {
                focusedField = .verificationCode
            } else {
                focusedField = nil
            }
        }
        .onChange(of: model.failure) { _, failure in
            errorFocused = failure != nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                model.clearSensitiveInput()
                focusedField = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: CGFloat.five.space8) {
            FiveWebsiteWordmark(height: 25)
            Spacer(minLength: CGFloat.five.space8)
            Button {
                onLanguageChange(!arabic)
            } label: {
                Text(arabic ? "English" : "العربية")
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.ink)
                    .padding(.horizontal, CGFloat.five.space12)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("auth-language")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .signIn:
            signInForm
        case .passwordReset:
            resetForm
        case .resetConfirmation:
            heading("auth.resetTitle", subtitle: "auth.resetSent")
            backFromReset
        case .mfa:
            verificationForm
        case .mfaUnavailable:
            challengeUnavailable
        case .termsRequired:
            terms
        case let .refused(reason):
            heading(reason.titleKey, subtitle: reason.detailKey)
            retryButton
            signOutButton
            AuthDeleteAccountButton(reason: reason, arabic: arabic, isBusy: model.isBusy, action: onDeleteAccount)
        case .sessionUnavailable:
            heading(
                "auth.title",
                subtitle: model.localCleanupUnavailable ? "auth.cleanupUnavailable" : "auth.unavailable"
            )
            if !model.localCleanupUnavailable {
                retryButton
            }
            signOutButton
        case .validating, .authorized:
            ProgressView(tr("auth.loading"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, CGFloat.five.space20)
                .accessibilityIdentifier("auth-session-validating")
        }
    }
}

private extension AuthFeatureView {
    var signInForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            DinaPortrait(.waving, size: 96)
            heading("auth.title", subtitle: "auth.subtitle")
            emailField(submit: {
                model.validateEmail()
                focusedField = model.emailIssue == nil ? .password : .email
            })
            FiveAuthField(
                tr("auth.password"),
                text: Binding(
                    get: { model.password },
                    set: { model.password = $0; model.passwordEdited() }
                ),
                kind: .password(showLabel: tr("auth.showPassword"), hideLabel: tr("auth.hidePassword")),
                placeholder: tr("auth.password"),
                error: model.passwordIssue.map { tr($0.rawValue) },
                isDisabled: model.isBusy,
                fieldIdentifier: "auth-password",
                focus: $focusedField,
                onSubmit: submitSignIn
            )
            failureMessage
            primary("auth.signIn", loading: "auth.signingIn", id: "auth-sign-in", enabled: model.canSignIn) {
                submitSignIn()
            }
            if model.isBusy {
                secondary("auth.cancel", id: "auth-cancel", allowWhileBusy: true) {
                    focusedField = nil
                    Task { await informShell(model.signOut(clearEmail: false)) }
                }
            } else {
                secondary("auth.forgotPassword", id: "auth-forgot") {
                    focusedField = nil
                    model.openPasswordReset()
                }
            }
        }
    }

    var verificationForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            heading("auth.otpTitle", subtitle: "auth.otpSubtitle")
            if model.factors.count > 1 {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Text(tr("auth.factor"))
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.ink)
                    Picker(tr("auth.factor"), selection: Binding(
                        get: { model.selectedFactorID },
                        set: { model.selectedFactorID = $0; model.code = ""; model.codeEdited() }
                    )) {
                        ForEach(Array(model.factors.enumerated()), id: \.element.id) { index, factor in
                            Text(factor.label(index: index, fallback: tr("auth.supportedAuthenticator")))
                                .tag(Optional(factor.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Color.five.ink)
                    .disabled(model.isBusy)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("auth-factor")
                }
            }
            FiveVerificationCodeField(
                tr("auth.otpCode"),
                code: Binding(get: { model.code }, set: { model.code = $0; model.codeEdited() }),
                placeholder: "000000",
                isDisabled: model.isBusy,
                pasteLabel: tr("auth.paste"),
                fieldIdentifier: "auth-code",
                focus: $focusedField
            )
            failureMessage
            primary("auth.verify", loading: "auth.verifying", id: "auth-verify", enabled: model.canVerify) {
                focusedField = nil
                Task {
                    await informShell(model.verify())
                    if model.step == .mfa, model.failure != nil {
                        focusedField = .verificationCode
                    }
                }
            }
            signOutButton
        }
    }

    var challengeUnavailable: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            if model.isBusy {
                ProgressView(tr("auth.loading"))
                    .frame(maxWidth: .infinity)
            } else {
                heading("auth.otpTitle", subtitle: model.failure == nil ? "auth.mfaUnavailable" : "auth.unavailable")
                failureMessage
                retryButton
            }
            signOutButton
        }
    }

    var resetForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            heading("auth.resetTitle", subtitle: "auth.subtitle")
            emailField(submit: submitReset)
            failureMessage
            primary("auth.sendReset", loading: "auth.loading", id: "auth-send-reset", enabled: model.canSendReset) {
                submitReset()
            }
            backFromReset
        }
    }

    var backFromReset: some View {
        secondary("auth.back", id: "auth-back") {
            focusedField = nil
            model.backFromReset()
        }
    }

    var retryButton: some View {
        primary("auth.retry", loading: "auth.loading", id: "auth-retry", enabled: !model.isBusy) {
            Task { await informShell(model.retrySession()) }
        }
    }

    @ViewBuilder
    var terms: some View {
        heading("auth.terms.title", subtitle: "auth.terms.detail")
        AuthTermsLinks(arabic: arabic)
        failureMessage
        primary("auth.terms.accept", loading: "auth.loading", id: "auth-accept-terms", enabled: !model.isBusy) {
            Task { await informShell(model.acceptTerms()) }
        }
        signOutButton
    }

    var signOutButton: some View {
        secondary("auth.signOut", id: "auth-sign-out", allowWhileBusy: true) {
            focusedField = nil
            Task { await informShell(model.signOut()) }
        }
    }
}

private extension AuthFeatureView {
    func emailField(submit: @escaping () -> Void) -> some View {
        FiveAuthField(
            tr("auth.email"),
            text: Binding(get: { model.email }, set: { model.email = $0; model.emailEdited() }),
            kind: .email,
            placeholder: tr("auth.email"),
            error: model.emailIssue.map { tr($0.rawValue) },
            isDisabled: model.isBusy,
            fieldIdentifier: "auth-email",
            focus: $focusedField,
            onSubmit: submit
        )
    }

    func heading(_ title: String, subtitle: String) -> some View {
        AuthHeading(title: tr(title), subtitle: tr(subtitle))
    }

    @ViewBuilder
    var failureMessage: some View {
        if let failure = model.failure {
            Text(tr(failure.localizationKey))
                .font(Font.five.hint)
                .foregroundStyle(Color.five.destructive)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityFocused($errorFocused)
                .accessibilityIdentifier("auth-error")
        }
    }

    func primary(
        _ title: String,
        loading: String,
        id: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let inactiveFill = colorScheme == .dark ? Color.five.surface : Color.five.grouped
        return Button(action: action) {
            HStack(spacing: CGFloat.five.space8) {
                if model.isBusy {
                    ProgressView()
                        .tint(Color.five.inkSecondary)
                        .accessibilityHidden(true)
                }
                Text(tr(model.isBusy ? loading : title))
                    .font(Font.five.button)
            }
            .foregroundStyle(enabled ? Color.five.onPrimaryAction : Color.five.inkSecondary)
            .padding(.horizontal, CGFloat.five.space16)
            .padding(.vertical, CGFloat.five.space8)
            .frame(maxWidth: .infinity, minHeight: FiveButtonMetrics.primaryHeight)
            .background(enabled ? Color.five.primaryAction : inactiveFill, in: Capsule())
            .overlay {
                if !enabled, colorScheme == .dark {
                    Capsule().strokeBorder(Color.five.inkSecondary.opacity(0.7), lineWidth: 1)
                }
            }
        }
        .buttonStyle(AuthPressStyle())
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    func secondary(
        _ title: String,
        id: String,
        allowWhileBusy: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(tr(title))
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(Color.five.ink)
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy && !allowWhileBusy)
        .accessibilityIdentifier(id)
    }

    func submitSignIn() {
        guard model.canSignIn else {
            return
        }
        focusedField = nil
        Task {
            await informShell(model.signIn())
            if model.emailIssue != nil {
                focusedField = .email
            } else if model.passwordIssue != nil {
                focusedField = .password
            }
        }
    }

    func submitReset() {
        guard model.canSendReset else {
            return
        }
        focusedField = nil
        Task {
            await model.requestPasswordReset()
            if model.emailIssue != nil {
                focusedField = .email
            }
        }
    }

    func informShell(_ state: SessionState?) {
        if let state {
            onSessionChanged(state)
        }
    }

    func tr(_ key: String) -> String {
        FiveLocalization.text(key, language: arabic ? .arabic : .english)
    }
}
