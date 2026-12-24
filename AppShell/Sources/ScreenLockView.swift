import DesignSystem
import FeatureHR
import SwiftUI

struct ScreenLockView: View {
    let model: AppModel

    @State private var confirmsSignOut = false

    var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                FiveWebsiteWordmark(height: 25)
                Text(copy("lock.screen.title"))
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(copy(model.screenLock.isAvailable ? "lock.screen.body" : "lock.screen.noPasscode"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .multilineTextAlignment(.center)
                unlockButton
                signOutButton
            }
            .padding(CGFloat.five.screenMargin)
            .frame(maxWidth: .infinity)
            .padding(.top, CGFloat.five.space20)
        }
        .background(Color.five.canvas.ignoresSafeArea())
        .environment(\.locale, model.language.locale)
        .environment(\.layoutDirection, model.language.layoutDirection)
        .preferredColorScheme(model.appearance.colorScheme)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("screen-lock-cover")
    }

    private var unlockButton: some View {
        Button {
            let reason = copy("lock.reason.unlock")
            Task { await model.screenLock.unlock(reason: reason) }
        } label: {
            Text(copy("lock.screen.unlock"))
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.screenLock.isChecking)
        .accessibilityIdentifier("screen-lock-unlock")
    }

    private var signOutButton: some View {
        Button(role: .destructive) {
            confirmsSignOut = true
        } label: {
            Text(copy("settings.signOut"))
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityIdentifier("screen-lock-sign-out")
        .confirmationDialog(copy("settings.signOut.title"), isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button(copy("settings.signOut"), role: .destructive) { model.signOut() }
                .accessibilityIdentifier("screen-lock-sign-out-confirm")
            Button(copy("action.cancel"), role: .cancel) {}
        } message: {
            Text(copy("settings.signOut.body"))
        }
    }

    private func copy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: model.language, table: "Account")
    }
}
