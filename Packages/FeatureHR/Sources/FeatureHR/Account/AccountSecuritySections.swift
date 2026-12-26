import DesignSystem
import SwiftUI

/// The password link and the screen lock.
struct AccountSecuritySections: View {
    let context: HRFeatureContext
    let password: PasswordLinkModel

    @State private var confirmsLink = false

    private var language: FiveAppLanguage {
        context.language
    }

    var body: some View {
        if password.isOffered {
            passwordSection
        }
        if let lock = context.account.screenLock {
            lockSection(lock)
        }
    }

    private var passwordSection: some View {
        Section {
            Button {
                confirmsLink = true
            } label: {
                Label(copy("password.change"), systemImage: "key")
                    .foregroundStyle(Color.five.ink)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .disabled(password.isSending)
            .accessibilityIdentifier("account-password")
            .confirmationDialog(copy("password.confirm.title"), isPresented: $confirmsLink, titleVisibility: .visible) {
                Button(copy("password.confirm.send")) { Task { await password.send() } }
                    .accessibilityIdentifier("account-password-send")
                Button(copy("action.cancel"), role: .cancel) {}
            } message: {
                Text(AccountCopy.format(
                    "password.confirm.body", language, FiveLocalization.isolateLTR(password.email ?? "")
                ))
            }
            if let outcome = password.outcome {
                Text(outcome == .sent ? sentText : copy(outcome.key))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("account-password-result")
            }
        }
    }

    /// The same neutral words as the sign-in screen.
    private var sentText: String {
        FiveFeatureLocalization.text("auth.resetSent", language: language, table: "EmployeeJourney")
    }

    private func lockSection(_ lock: ScreenLockModel) -> some View {
        Section {
            Toggle(copy("lock.title"), isOn: Binding(
                get: { lock.settings.isOn },
                set: { isOn in
                    let reason = copy(isOn ? "lock.reason.on" : "lock.reason.off")
                    Task { await lock.setOn(isOn, reason: reason) }
                }
            ))
            .disabled(!lock.isAvailable || lock.isChecking)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("screen-lock-toggle")
            if lock.settings.isOn {
                ForEach(ScreenLockDelay.allCases, id: \.self) { delay in
                    AccountChoiceRow(
                        title: copy(Self.key(delay)), isChosen: lock.settings.delay == delay,
                        id: "screen-lock-delay-\(delay.rawValue)"
                    ) { lock.setDelay(delay) }
                }
            }
        } header: {
            Text(copy("lock.title"))
        } footer: {
            Text(copy(lock.isAvailable ? "lock.footer" : "lock.noPasscode"))
                .accessibilityIdentifier("screen-lock-footer")
        }
    }

    private static func key(_ delay: ScreenLockDelay) -> String {
        switch delay {
        case .atOnce: "lock.delay.atOnce"
        case .oneMinute: "lock.delay.oneMinute"
        case .fiveMinutes: "lock.delay.fiveMinutes"
        }
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}

/// One of a few choices, with a tick on the current one.
struct AccountChoiceRow: View {
    let title: String
    let isChosen: Bool
    let id: String
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack {
                Text(title).foregroundStyle(Color.five.ink)
                Spacer()
                if isChosen {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}
