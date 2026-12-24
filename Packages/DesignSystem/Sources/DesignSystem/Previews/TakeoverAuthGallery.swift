#if DEBUG
import SwiftUI

/// Synthetic fixtures use a reserved, non-deliverable domain and never reach a service.
private enum AuthReviewFixture {
    static let address = ["employee", "example.invalid"].joined(separator: "@")
    static let samplePassword = String(repeating: "x", count: 8)
    static let sampleCode = "246810"

    static func matches(_ email: String, _ password: String) -> Bool {
        email.lowercased() == address && password == samplePassword
    }
}

/// Review-only local steps. The caller owns the app shell and synthetic signed-in session.
public struct TakeoverAuthGallery: View {
    public enum Scenario: String, CaseIterable {
        case signIn
        case invalid
        case filled
        case verification
        case verificationFilled
        case verificationError
    }

    private enum Step: Equatable {
        case signIn
        case verification
        case complete
    }

    private let appearance: ColorScheme
    private let initialArabic: Bool
    private let onAuthenticated: (() -> Void)?
    private let onCancel: (() -> Void)?
    private let onLanguageChange: ((Bool) -> Void)?
    @State private var step: Step
    @State private var arabic: Bool
    @State private var email: String
    @State private var password: String
    @State private var code: String
    @State private var emailTouched: Bool
    @State private var signInFailed = false
    @State private var codeFailed: Bool
    @State private var shouldFocusCode = false
    @FocusState private var focusedField: FiveAuthFocus?

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool = false,
        scenario: Scenario = .signIn,
        onAuthenticated: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onLanguageChange: ((Bool) -> Void)? = nil
    ) {
        self.appearance = appearance
        initialArabic = arabic
        self.onAuthenticated = onAuthenticated
        self.onCancel = onCancel
        self.onLanguageChange = onLanguageChange
        let verification = [Scenario.verification, .verificationFilled, .verificationError].contains(scenario)
        _step = State(initialValue: verification ? .verification : .signIn)
        _arabic = State(initialValue: arabic)
        _email = State(initialValue: Self.fixtureEmail(scenario))
        _password = State(initialValue: [Scenario.invalid, .filled].contains(scenario) ? AuthReviewFixture
            .samplePassword : "")
        _code = State(initialValue: Self.fixtureCode(scenario))
        _emailTouched = State(initialValue: scenario == .invalid)
        _codeFailed = State(initialValue: scenario == .verificationError)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space20) {
                header
                switch step {
                case .signIn:
                    signInForm
                case .verification:
                    verificationForm
                case .complete:
                    Text(localized(
                        "Preview complete. No account was signed in.",
                        "اكتملت المعاينة. لم يتم تسجيل الدخول."
                    ))
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                }
                reviewTools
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
        .preferredColorScheme(appearance)
        .onChange(of: initialArabic) { _, value in arabic = value }
        .onChange(of: focusedField) { old, new in
            if old == .email, new != .email, !email.isEmpty {
                emailTouched = true
            }
        }
    }

    private var header: some View {
        HStack(spacing: CGFloat.five.space8) {
            if step != .signIn || onCancel != nil {
                Button(action: goBack) {
                    FiveSymbolImage(name: "chevron.backward")
                        .font(Font.five.headline)
                        .frame(width: CGFloat.five.minTapTarget, height: CGFloat.five.minTapTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.five.ink)
                .accessibilityLabel(localized("Back", "رجوع"))
                .accessibilityIdentifier("auth-review-back")
            } else {
                Circle()
                    .fill(Color.five.brandMark)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            Text("The Five")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)

            Spacer(minLength: CGFloat.five.space8)

            Button {
                arabic.toggle()
                onLanguageChange?(arabic)
            } label: {
                Text(arabic ? "English" : "العربية")
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.ink)
                    .padding(.horizontal, CGFloat.five.space12)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("auth-review-language")
        }
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            heading(
                title: localized("Sign in", "تسجيل الدخول"),
                subtitle: localized("Use your work email.", "استخدم بريد العمل الإلكتروني.")
            )
            FiveAuthField(
                localized("Work email", "بريد العمل الإلكتروني"),
                text: $email,
                kind: .email,
                placeholder: localized("Work email address", "عنوان بريد العمل"),
                error: emailTouched && !plausibleEmail ? localized(
                    "Enter a complete email address.",
                    "أدخل عنوان بريد إلكتروني كاملاً."
                )
                    : nil,
                fieldIdentifier: "auth-review-email",
                focus: $focusedField,
                onSubmit: {
                    emailTouched = true
                    focusedField = plausibleEmail ? .password : .email
                }
            )
            FiveAuthField(
                localized("Password", "كلمة المرور"),
                text: $password,
                kind: .password(
                    showLabel: localized("Show password", "إظهار كلمة المرور"),
                    hideLabel: localized("Hide password", "إخفاء كلمة المرور")
                ),
                placeholder: localized("Your password", "كلمة المرور"),
                fieldIdentifier: "auth-review-password",
                focus: $focusedField,
                onSubmit: submitSignIn
            )
            if signInFailed {
                Text(localized(
                    "Use the demo details below to continue this preview.",
                    "استخدم بيانات المعاينة أدناه للمتابعة."
                ))
                .font(Font.five.hint)
                .foregroundStyle(Color.five.destructive)
                .fixedSize(horizontal: false, vertical: true)
            }
            primaryAction(
                localized("Sign in", "تسجيل الدخول"),
                identifier: "auth-review-sign-in",
                disabled: email.isEmpty || password.isEmpty,
                action: submitSignIn
            )
        }
        .onChange(of: email) { _, _ in signInFailed = false }
        .onChange(of: password) { _, _ in signInFailed = false }
    }

    private var verificationForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            heading(
                title: localized("Verify your identity", "تأكيد الهوية"),
                subtitle: localized(
                    "Enter the 6-digit code from your authenticator app.",
                    "أدخل الرمز المكوّن من 6 أرقام من تطبيق المصادقة."
                )
            )
            FiveVerificationCodeField(
                localized("Verification code", "رمز التحقق"),
                code: $code,
                placeholder: localized("6-digit code", "رمز من 6 أرقام"),
                error: codeFailed ? localized("That code did not match. Try again.", "الرمز غير صحيح. حاول مرة أخرى.")
                    : nil,
                pasteLabel: localized("Paste code", "لصق الرمز"),
                fieldIdentifier: "auth-review-code",
                focus: $focusedField
            )
            primaryAction(
                localized("Verify code", "تأكيد الرمز"),
                identifier: "auth-review-verify",
                disabled: code.count != 6,
                action: submitVerification
            )
        }
        .onChange(of: code) { _, _ in codeFailed = false }
        .task {
            if shouldFocusCode {
                shouldFocusCode = false
                await Task.yield()
                if step == .verification, !Task.isCancelled {
                    focusedField = .verificationCode
                }
            }
        }
    }

    private func heading(title: String, subtitle: String) -> some View {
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

private extension TakeoverAuthGallery {
    func primaryAction(
        _ title: String,
        identifier: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(Font.five.button)
                .foregroundStyle(disabled ? Color.five.inkSecondary : Color.five.onPrimaryAction)
                .padding(.horizontal, CGFloat.five.space16)
                .padding(.vertical, CGFloat.five.space8)
                .frame(maxWidth: .infinity, minHeight: FiveButtonMetrics.primaryHeight)
                .background(disabled ? Color.five.grouped : Color.five.primaryAction, in: Capsule())
        }
        .buttonStyle(FivePressStyle())
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    var reviewTools: some View {
        if step != .complete {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(localized("Design preview only · no account requests", "معاينة التصميم فقط · لا طلبات حقيقية"))
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                Button {
                    if step == .signIn {
                        email = AuthReviewFixture.address
                        password = AuthReviewFixture.samplePassword
                        signInFailed = false
                    } else {
                        code = AuthReviewFixture.sampleCode
                        codeFailed = false
                    }
                } label: {
                    Text(step == .signIn
                        ? localized("Use demo details", "استخدام بيانات المعاينة")
                        : localized("Use demo code 246810", "استخدام رمز المعاينة 246810"))
                        .font(Font.five.secondary.weight(.semibold))
                        .foregroundStyle(Color.five.ink)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("auth-review-fill-fixture")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private extension TakeoverAuthGallery {
    var plausibleEmail: Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2
            && !parts[0].isEmpty
            && parts[1].contains(".")
            && !parts[1].hasSuffix(".")
            && !email.contains(where: \.isWhitespace)
    }

    func submitSignIn() {
        emailTouched = true
        guard plausibleEmail else {
            focusedField = .email
            return
        }
        guard !password.isEmpty else {
            focusedField = .password
            return
        }
        guard AuthReviewFixture.matches(email, password) else {
            signInFailed = true
            return
        }
        focusedField = nil
        password = ""
        signInFailed = false
        code = ""
        codeFailed = false
        shouldFocusCode = true
        step = .verification
    }

    func submitVerification() {
        guard step == .verification else {
            return
        }
        guard code == AuthReviewFixture.sampleCode else {
            codeFailed = true
            focusedField = .verificationCode
            return
        }
        focusedField = nil
        code = ""
        email = ""
        step = .complete
        onAuthenticated?()
    }

    func goBack() {
        focusedField = nil
        password = ""
        code = ""
        codeFailed = false
        shouldFocusCode = false
        signInFailed = false
        emailTouched = false
        if step == .signIn {
            onCancel?()
        } else {
            step = .signIn
        }
    }

    func localized(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }

    static func fixtureEmail(_ scenario: Scenario) -> String {
        switch scenario {
        case .invalid:
            "employee@"
        case .filled, .verification, .verificationFilled, .verificationError:
            AuthReviewFixture.address
        case .signIn:
            ""
        }
    }

    static func fixtureCode(_ scenario: Scenario) -> String {
        switch scenario {
        case .verificationFilled:
            AuthReviewFixture.sampleCode
        case .verificationError:
            "111111"
        default:
            ""
        }
    }
}
#endif
