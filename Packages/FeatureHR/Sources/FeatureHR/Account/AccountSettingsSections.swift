import DesignSystem
import SwiftUI

/// The parts every signed-in account has, with or without an employee record.
struct AccountSettingsSections: View {
    static let termsAddress = "https://thefive.space/company/terms"
    static let privacyAddress = "https://thefive.space/company/privacy"

    let context: HRFeatureContext
    let password: PasswordLinkModel
    let openSessions: () -> Void
    let openDeletion: () -> Void

    @State private var confirmsSignOut = false

    private var language: FiveAppLanguage {
        context.language
    }

    var body: some View {
        Section(copy("settings.title")) {
            Picker(
                copy("settings.language"),
                selection: Binding(get: { context.language }, set: { context.account.setLanguage($0) })
            ) {
                Text(verbatim: "English").tag(FiveAppLanguage.english)
                Text(verbatim: "العربية").tag(FiveAppLanguage.arabic)
            }
            .accessibilityIdentifier("account-language")
            button("settings.devices", symbol: "laptopcomputer.and.iphone", id: "account-devices", action: openSessions)
        }
        Section(copy("appearance.title")) {
            ForEach(AppAppearance.allCases, id: \.self) { choice in
                AccountChoiceRow(
                    title: copy("appearance.\(choice.rawValue)"), isChosen: context.account.appearance == choice,
                    id: "appearance-\(choice.rawValue)"
                ) { context.account.setAppearance(choice) }
            }
        }
        AccountSecuritySections(context: context, password: password)
        Section {
            link("settings.privacy", Self.privacyAddress, id: "account-privacy")
            link("settings.terms", Self.termsAddress, id: "account-terms")
            if let version = Self.version(Bundle.main.infoDictionary) {
                HStack {
                    Text(copy("settings.version"))
                    Spacer()
                    Text(FiveLocalization.isolateLTR(version)).foregroundStyle(Color.five.inkSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        Section {
            button("settings.signOut", symbol: "rectangle.portrait.and.arrow.right", id: "account-sign-out") {
                confirmsSignOut = true
            }
            .confirmationDialog(
                copy("settings.signOut.title"), isPresented: $confirmsSignOut, titleVisibility: .visible
            ) {
                Button(copy("settings.signOut"), role: .destructive) { context.account.signOut() }
                    .accessibilityIdentifier("account-sign-out-confirm")
                Button(copy("action.cancel"), role: .cancel) {}
            } message: {
                Text(copy("settings.signOut.body"))
            }
            Button(role: .destructive, action: openDeletion) {
                Label(copy("settings.delete"), systemImage: "trash")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityIdentifier("account-delete")
        }
    }

    static func version(_ info: [String: Any]?) -> String? {
        guard let name = info?["CFBundleShortVersionString"] as? String else { return nil }
        guard let build = info?["CFBundleVersion"] as? String else { return name }
        return "\(name) (\(build))"
    }

    private func button(_ key: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(copy(key), systemImage: symbol)
                .foregroundStyle(Color.five.ink)
                .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func link(_ key: String, _ address: String, id: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                Label(copy(key), systemImage: "arrow.up.forward.square")
                    .foregroundStyle(Color.five.ink)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityIdentifier(id)
        }
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}
