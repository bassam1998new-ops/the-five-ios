import CoreContracts
import CoreNetwork
import DesignSystem
import FeatureAuth
import FeatureHR
import SwiftUI

@MainActor
struct RootView: View {
    @State private var model: AppShellModel?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("employee-journey-language") private var savedLanguage = "en"
    private let spaceFeature: (@MainActor (HRSpaceFeatureContext, AppShellModel) -> AnyView?)?

    init(
        model: AppShellModel? = nil,
        spaceFeature: (@MainActor (HRSpaceFeatureContext, AppShellModel) -> AnyView?)? = nil
    ) {
        _model = State(initialValue: model)
        self.spaceFeature = spaceFeature
    }

    var body: some View {
        if let model {
            journey(model)
                .task { await model.observeSession() }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .background {
                        model.auth.clearSensitiveInput()
                    }
                    model.sceneChanged(active: phase == .active)
                }
        } else {
            launchUnavailable
                .task {
                    model = AppShellModel.configured(
                        gate: MobileLaunchGate.currentContract, serverURL: nil,
                        language: FiveAppLanguage(rawValue: savedLanguage) ?? .english
                    )
                }
        }
    }

    private func journey(_ model: AppShellModel) -> some View {
        Group {
            if case .authorized = model.state, !model.admission.canAdmit {
                VStack(spacing: CGFloat.five.space16) {
                    FiveWebsiteWordmark(height: 25)
                    if model.admission.active {
                        ProgressView(FiveLocalization.text("auth.loading", language: model.language))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.five.canvas)
            } else if case .authorized = model.state, model.usesSpaceNavigation {
                HRSpaceShell(model: model) { context in
                    if let feature = spaceFeature?(context, model) {
                        feature
                    } else {
                        HRSpaceFeatureUnavailableView(language: model.language)
                    }
                }
            } else if case .authorized = model.state {
                AuthenticatedShell(
                    router: Binding(get: { model.router }, set: { model.applyRouter($0) }),
                    language: model.language,
                    onRefresh: { ticket in Task { await model.refresh(ticket) } },
                    onSignOut: { model.signOut() },
                    onLanguageChange: { model.changeLanguage($0) },
                    content: { route in
                        feature(route, model: model)
                    }
                )
            } else {
                AuthFeatureView(
                    model: model.auth,
                    arabic: model.language == .arabic,
                    onLanguageChange: { model.changeLanguage($0 ? .arabic : .english) },
                    onSessionChanged: { _ in Task { await model.authChanged() } },
                    sessionSignal: model.state
                )
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { fixtureLabel(model) }
        .environment(\.locale, model.language.locale)
        .environment(\.layoutDirection, model.language.layoutDirection)
    }

    @ViewBuilder
    private func fixtureLabel(_ model: AppShellModel) -> some View {
        if model.isFixture {
            Text(FiveLocalization.text("fixture.previewOnly", language: model.language))
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, CGFloat.five.space8)
                .background(Color.five.canvas)
                .accessibilityIdentifier("employee-fixture-label")
        }
    }

    @ViewBuilder
    private func feature(_ route: AppRoute, model: AppShellModel) -> some View {
        switch route {
        case .destination(.hr, .home):
            EmployeeHomeReadView(model: model.employee, arabic: model.language == .arabic)
                .navigationTitle(FiveLocalization.text("shell.home", language: model.language))
        case .destination(.hr, .ownLeave):
            OwnLeaveReadView(model: model.employee, arabic: model.language == .arabic)
                .navigationTitle(FiveLocalization.text("shell.leave", language: model.language))
        default:
            EmptyView()
        }
    }

    private var launchUnavailable: some View {
        let language = FiveAppLanguage(rawValue: savedLanguage) ?? .english
        return VStack(spacing: CGFloat.five.space16) {
            HStack {
                FiveWebsiteWordmark(height: 25)
                Spacer()
                Button(language == .arabic ? "English" : "العربية") {
                    savedLanguage = language == .arabic ? FiveAppLanguage.english.rawValue : FiveAppLanguage.arabic
                        .rawValue
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("app-language")
            }
            Spacer()
            Image(systemName: "exclamationmark.circle")
                .font(.largeTitle)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            Text(FiveLocalization.text("config.unavailable", language: language))
                .font(Font.five.headline)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("app-availability-title")
            Spacer()
        }
        .padding(CGFloat.five.screenMargin)
        .foregroundStyle(Color.five.ink)
        .background(Color.five.canvas.ignoresSafeArea())
        .environment(\.locale, language.locale)
        .environment(\.layoutDirection, language.layoutDirection)
    }
}
