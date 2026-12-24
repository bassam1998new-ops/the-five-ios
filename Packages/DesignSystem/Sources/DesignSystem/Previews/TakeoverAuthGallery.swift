#if DEBUG
import SwiftUI

/// Review-only, synthetic auth scenes. No requests, credentials, routing or session side effects.
public struct TakeoverAuthGallery: View {
    public enum Scenario: String, CaseIterable {
        case signIn
        case invalid
        case verification
    }

    private let appearance: ColorScheme
    private let scenario: Scenario
    @State private var arabic: Bool
    @State private var email: String
    @State private var password: String
    @State private var code = ""
    @State private var checked = false

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool = false,
        scenario: Scenario = .signIn
    ) {
        self.appearance = appearance
        self.scenario = scenario
        _arabic = State(initialValue: arabic)
        _email = State(initialValue: scenario == .invalid ? "employee@" : "")
        _password = State(initialValue: scenario == .invalid ? String(repeating: "x", count: 8) : "")
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space24) {
                header
                if scenario == .verification {
                    verificationForm
                } else {
                    signInForm
                }
                reviewNote
            }
            .padding(.horizontal, CGFloat.five.screenMargin)
            .padding(.vertical, CGFloat.five.space24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .background(Color.five.canvas.ignoresSafeArea())
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: arabic ? "ar_SA" : "en_US"))
        .preferredColorScheme(appearance)
    }

    private var header: some View {
        HStack(spacing: CGFloat.five.space8) {
            Circle()
                .fill(Color.five.brandMark)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text("The Five")
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)

            Spacer(minLength: CGFloat.five.space12)

            Button {
                arabic.toggle()
            } label: {
                Text(arabic ? "English" : "العربية")
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.ink)
                    .padding(.horizontal, CGFloat.five.space12)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .background(
                        Color.five.surface,
                        in: Capsule()
                    )
                    .overlay {
                        Capsule().strokeBorder(Color.five.hairline, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("auth-review-language")
        }
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space20) {
            heading(
                title: localized("Welcome back", "أهلاً بعودتك"),
                subtitle: localized(
                    "Sign in with your work email.",
                    "سجّل الدخول باستخدام بريدك الإلكتروني للعمل."
                )
            )
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                FiveAuthField(
                    localized("Work email", "البريد الإلكتروني للعمل"),
                    text: $email,
                    kind: .email,
                    placeholder: localized("Enter your email", "أدخل بريدك الإلكتروني"),
                    error: invalidEmail ? localized(
                        "Enter a complete email address.",
                        "أدخل عنوان بريد إلكتروني كاملاً."
                    ) : nil
                )
                .accessibilityIdentifier("auth-review-email")
                FiveAuthField(
                    localized("Password", "كلمة المرور"),
                    text: $password,
                    kind: .password(
                        showLabel: localized("Show password", "إظهار كلمة المرور"),
                        hideLabel: localized("Hide password", "إخفاء كلمة المرور")
                    ),
                    placeholder: localized("Enter your password", "أدخل كلمة المرور")
                )
                .accessibilityIdentifier("auth-review-password")
            }

            VStack(spacing: CGFloat.five.space8) {
                FiveButton(
                    localized("Sign in", "تسجيل الدخول"),
                    isDisabled: email.isEmpty || password.isEmpty
                ) {
                    checked = true
                }
                .accessibilityIdentifier("auth-review-sign-in")

                // No recovery endpoint or fake navigation is part of this review.
                Button(localized("Forgot password?", "نسيت كلمة المرور؟")) {}
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.inkTertiary)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(true)
            }

            if checked, !invalidEmail {
                localReceipt
            }
        }
        .onChange(of: email) { _, _ in checked = false }
        .onChange(of: password) { _, _ in checked = false }
    }

    private var verificationForm: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space20) {
            heading(
                title: localized("Verify it’s you", "أكّد هويتك"),
                subtitle: localized(
                    "Enter the 6-digit code from your authenticator app.",
                    "أدخل الرمز المكوّن من 6 أرقام من تطبيق المصادقة."
                )
            )
            FiveVerificationCodeField(
                localized("Verification code", "رمز التحقق"),
                code: $code,
                placeholder: "000000",
                helper: localized("You can paste the full code.", "يمكنك لصق الرمز بالكامل.")
            )
            .accessibilityIdentifier("auth-review-code")
            FiveButton(
                localized("Verify", "تحقق"),
                isDisabled: code.count != 6
            ) {
                checked = true
            }
            .accessibilityIdentifier("auth-review-verify")
            if checked {
                localReceipt
            }
        }
        .onChange(of: code) { _, _ in checked = false }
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

    private var reviewNote: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Divider()
                .overlay(Color.five.hairline)
            Text(localized(
                "Design review · demo fields only. No sign-in or recovery request is sent.",
                "مراجعة التصميم فقط. لن يتم إرسال طلب لتسجيل الدخول أو استعادة كلمة المرور."
            ))
            .font(Font.five.hint)
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var localReceipt: some View {
        Text(localized(
            "Form checked locally. Nothing was sent.",
            "تمت مراجعة النموذج محليًا. لم يتم إرسال أي شيء."
        ))
        .font(Font.five.hint)
        .foregroundStyle(Color.five.inkSecondary)
    }

    private var invalidEmail: Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        let looksComplete = parts.count == 2
            && !parts[0].isEmpty
            && parts[1].contains(".")
            && !parts[1].hasSuffix(".")
            && !email.contains(where: \.isWhitespace)
        return (scenario == .invalid || checked) && !looksComplete
    }

    private func localized(_ english: String, _ arabicText: String) -> String {
        arabic ? arabicText : english
    }
}
#endif
