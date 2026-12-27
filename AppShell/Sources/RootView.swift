import CoreAuth
import CoreNetwork
import DesignSystem
import FeatureAuth
import FeatureHR
import SwiftUI

/// Chooses the one screen a person is on: launch check, sign-in, or their workspace.
@MainActor
struct RootView: View {
    /// Nil when this build carries no usable server address.
    let model: AppModel?
    var isPreview = false

    @Environment(\.scenePhase) private var scenePhase
    @State private var cover = PrivacyCover()
    @State private var lockCover = ScreenLockCover()

    var body: some View {
        if let model {
            screen(model)
                // Here, not on the sign-in screen, so the outcome stays up when the session ends.
                .sheet(
                    isPresented: Binding(
                        get: { model.showsAccountDeletion }, set: { model.showsAccountDeletion = $0 }
                    ),
                    onDismiss: { model.accountDeletionClosed() },
                    content: { accountDeletion(model) }
                )
                .overlay(alignment: .top) { previewLabel(model.language) }
                // Stands in until the lock window is up, and keeps what is under it out of VoiceOver.
                .overlay {
                    if model.screenLock.isLocked {
                        Color.five.canvas.ignoresSafeArea()
                    }
                }
                .accessibilityHidden(model.screenLock.isLocked)
                .preferredColorScheme(model.appearance.colorScheme)
                .environment(\.locale, model.language.locale)
                .environment(\.layoutDirection, model.language.layoutDirection)
                .onChange(of: model.screenLock.isLocked, initial: true) { _, locked in
                    lockCover.show(locked, model: model)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    // Locks before the privacy cover lifts, so nothing shows in between.
                    followLock(model, phase)
                    // The cover hides private content while the root retires background leases.
                    cover.isVisible = phase != .active && !isPreview
                    if phase == .background {
                        model.setForeground(false)
                        model.auth.clearSensitiveInput()
                    }
                }
                .task(id: scenePhase == .active) {
                    guard scenePhase == .active else { return }
                    model.setForeground(true)
                    await model.activate()
                    guard !Task.isCancelled else { return }
                    await model.keepAccessFresh()
                }
        } else {
            let language = AppPreferences().language
            GateView(gate: .unavailable, language: language)
                .environment(\.locale, language.locale)
                .environment(\.layoutDirection, language.layoutDirection)
        }
    }

    private func followLock(_ model: AppModel, _ phase: ScenePhase) {
        switch phase {
        case .background: model.screenLock.enteredBackground()
        case .active: model.screenLock.becameActive()
        default: return
        }
        lockCover.show(model.screenLock.isLocked, model: model)
        if phase == .active {
            let reason = FiveFeatureLocalization.text("lock.reason.unlock", language: model.language, table: "Account")
            Task { await model.screenLock.unlockOnItsOwn(reason: reason) }
        }
    }

    @ViewBuilder
    private func screen(_ model: AppModel) -> some View {
        switch model.phase {
        case .starting:
            StartingView(language: model.language)
        case let .blocked(gate):
            GateView(gate: gate, language: model.language, isChecking: model.isChecking) {
                Task { await model.activate() }
            }
        case .running:
            running(model)
        }
    }

    @ViewBuilder
    private func running(_ model: AppModel) -> some View {
        if let workspace = model.workspace {
            WorkspaceView(model: model, workspace: workspace)
                .id(workspace.id)
        } else if model.accessUnverified {
            AccessUnverifiedView(model: model)
        } else if case .authorized = model.session {
            StartingView(language: model.language)
        } else {
            AuthFeatureView(
                model: model.auth,
                arabic: model.language == .arabic,
                onLanguageChange: { model.language = $0 ? .arabic : .english },
                onSessionChanged: { _ in },
                sessionSignal: model.session,
                onDeleteAccount: deleteAccountEntry(model)
            )
        }
    }

    private func deleteAccountEntry(_ model: AppModel) -> (@MainActor () -> Void)? {
        guard model.accountDeletion != nil else { return nil }
        return { model.showsAccountDeletion = true }
    }

    @ViewBuilder
    private func accountDeletion(_ model: AppModel) -> some View {
        if let flow = model.accountDeletion {
            AccountDeletionView(flow: flow, language: model.language, signOut: { model.signOut() })
                .environment(\.locale, model.language.locale)
                .environment(\.layoutDirection, model.language.layoutDirection)
        }
    }

    @ViewBuilder
    private func previewLabel(_ language: FiveAppLanguage) -> some View {
        if isPreview {
            Text(FiveLocalization.text("fixture.previewOnly", language: language))
                .font(.caption2)
                .dynamicTypeSize(.large)
                .foregroundStyle(Color.five.inkSecondary)
                // In the gap under the status bar, so it never covers a control or moves a page.
                .offset(y: -CGFloat.five.space12)
                .allowsHitTesting(false)
                .accessibilityIdentifier("preview-label")
        }
    }
}

struct StartingView: View {
    let language: FiveAppLanguage

    var body: some View {
        VStack(spacing: CGFloat.five.space16) {
            FiveWebsiteWordmark(height: 25)
            ProgressView(FiveLocalization.text("auth.loading", language: language))
                .accessibilityIdentifier("app-starting")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.five.canvas.ignoresSafeArea())
    }
}
