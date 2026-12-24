import CoreContracts
import CoreEntitlements
import DesignSystem
import FeatureHR
import SwiftUI

/// The selected HR space is separate from ProductSwitcher. This shell only mounts a
/// route with a current presentation lease; feature implementations keep their own grants.
@MainActor
struct HRSpaceShell<Content: View>: View {
    let model: AppShellModel
    @ViewBuilder let content: (HRSpaceFeatureContext) -> Content

    var body: some View {
        Group {
            if let context = model.spaceFeatureContext() {
                VStack(spacing: 0) {
                    header(context)
                    Divider()
                    destinations(context)
                }
                .background(Color.five.canvas)
            } else {
                accessState
            }
        }
        .accessibilityIdentifier("hr-space-shell")
        .task(id: model.router.refreshDeadline) {
            guard let deadline = model.router.refreshDeadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                if !Task.isCancelled {
                    model.expireSpaceAuthority()
                }
            } catch {
                // A new authority snapshot or shell lifetime cancelled this expiry timer.
            }
        }
        .onOpenURL { _ in model.refuseUnverifiedSpaceLink() }
        .alert(copy("shell.restrictedRoute"), isPresented: Binding(
            get: { model.refusedSpaceDestination },
            set: { presented in
                if !presented {
                    model.dismissSpaceRefusal()
                }
            }
        )) {
            Button(copy("shell.dismiss"), role: .cancel) { model.dismissSpaceRefusal() }
        }
    }

    private func header(_ context: HRSpaceFeatureContext) -> some View {
        HStack(spacing: CGFloat.five.space8) {
            FiveWebsiteWordmark(product: .hr, height: 24)
            Spacer(minLength: 0)
            if model.availableHRSpaces.count > 1 {
                Menu {
                    ForEach(model.availableHRSpaces, id: \.self) { space in
                        Button {
                            model.selectHRSpace(space)
                        } label: {
                            if context.destination.space == space {
                                Label(spaceName(space), systemImage: "checkmark")
                            } else {
                                Text(spaceName(space))
                            }
                        }
                        .accessibilityIdentifier(space == .management ? "hr-space-management" : "hr-space-employee")
                    }
                } label: {
                    HStack(spacing: CGFloat.five.space4) {
                        Text(spaceName(context.destination.space))
                            .font(Font.five.secondary.weight(.semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(Font.five.hint)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityLabel(copy("space.switch"))
                .accessibilityValue(spaceName(context.destination.space))
                .accessibilityIdentifier("hr-space-switch")
            } else {
                Text(spaceName(context.destination.space))
                    .font(Font.five.secondary.weight(.semibold))
                    .accessibilityIdentifier("hr-space-current")
            }
            accountMenu
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .background(Color.five.canvas)
    }

    private var accountMenu: some View {
        Menu {
            Button(copy("shell.languageEnglish")) { model.changeLanguage(.english) }
            Button(copy("shell.languageArabic")) { model.changeLanguage(.arabic) }
            Button(copy("shell.signOut"), role: .destructive) { model.signOut() }
                .accessibilityIdentifier("shell-sign-out")
        } label: {
            Image(systemName: "person.crop.circle")
                .font(.title3)
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(copy("shell.account"))
        .accessibilityIdentifier("hr-space-account")
    }

    @ViewBuilder
    private func destinations(_ context: HRSpaceFeatureContext) -> some View {
        let routes = model.availableSpaceDestinations
        let tabs = HRSpaceTab.ordered(for: context.destination.space).filter { tab in
            routes.contains { $0.shellTab == tab }
        }
        if tabs.count == 1 {
            page(context, routes: routes)
                .id(context.navigationEpoch)
        } else {
            TabView(selection: Binding(
                get: { model.spaceFeatureContext()?.destination.shellTab ?? context.destination.shellTab },
                set: { tab in
                    if model.spaceFeatureContext()?.destination.shellTab != tab,
                       let first = model.availableSpaceDestinations.first(where: { $0.shellTab == tab })
                    {
                        model.openSpaceDestination(first)
                    }
                }
            )) {
                ForEach(tabs, id: \.self) { tab in
                    Group {
                        if let selected = model.spaceFeatureContext(), selected.destination.shellTab == tab {
                            page(selected, routes: routes)
                        }
                    }
                    .tabItem { Label(copy(tab.titleKey), systemImage: tab.symbol) }
                    .tag(tab)
                }
            }
            .id(context.navigationEpoch)
        }
    }

    private func page(_ context: HRSpaceFeatureContext, routes: [HRSpaceDestination]) -> some View {
        let siblings = routes.filter { $0.shellTab == context.destination.shellTab }
        return NavigationStack {
            content(context)
                .navigationTitle(copy(context.destination.shellTitleKey))
                .toolbar {
                    if siblings.count > 1 {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                ForEach(siblings, id: \.self) { route in
                                    Button {
                                        model.openSpaceDestination(route)
                                    } label: {
                                        if route == context.destination {
                                            Label(copy(route.shellTitleKey), systemImage: "checkmark")
                                        } else {
                                            Text(copy(route.shellTitleKey))
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
                                    .accessibilityHidden(true)
                            }
                            .accessibilityLabel(copy("space.pages"))
                            .accessibilityIdentifier("hr-space-pages")
                        }
                    }
                }
        }
        .id(context.destination)
    }

    private var accessState: some View {
        VStack(spacing: CGFloat.five.space16) {
            FiveWebsiteWordmark(product: .hr, height: 24)
            if model.spaceShellState == .loading {
                ProgressView(copy("shell.accessLoading"))
                    .accessibilityIdentifier("hr-space-loading")
            } else {
                Image(systemName: "lock")
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                Text(copy(model.spaceShellState == .noProduct ? "shell.noProduct" : "shell.accessUnavailable"))
                    .font(Font.five.headline)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hr-space-unavailable")
                Button(copy("shell.retry")) { model.refreshSpaceAuthority() }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("hr-space-retry")
            }
            Button(copy("shell.signOut"), role: .destructive) { model.signOut() }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("shell-sign-out")
        }
        .padding(CGFloat.five.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.five.canvas)
    }

    private func spaceName(_ space: HRSpace) -> String {
        switch space {
        case .management: copy("space.management")
        case .employee: copy(model.employeeSpaceIdentity == .unlinked ? "space.work" : "space.employee")
        }
    }

    private func copy(_ key: String) -> String {
        FiveLocalization.text(key, language: model.language)
    }
}

/// Default synthetic route content only. The route builder can replace these screens with
/// independently scoped feature views when their implementations and grants are integrated.
@MainActor
struct HRSpaceReviewContent: View {
    let model: AppShellModel
    let context: HRSpaceFeatureContext

    var body: some View {
        switch context.destination {
        case .management(.home):
            reviewState(
                "space.management", detail: "space.managementReview",
                symbol: "person.2", identifier: "hr-space-management-home"
            )
        case .employee(.home):
            if case .linked = context.employeeIdentity {
                EmployeeHomeReadView(model: model.employee, arabic: model.language == .arabic)
            } else {
                reviewState(
                    "space.sharedHome", detail: "space.unlinkedNotice",
                    symbol: "person.crop.circle", identifier: "hr-space-limited-home"
                )
            }
        case .employee(.leave):
            if context.ownEmployeeID != nil {
                OwnLeaveReadView(model: model.employee, arabic: model.language == .arabic)
            }
        case .employee(.me):
            account
        default:
            reviewState(
                "shell.accessUnavailable", detail: "space.routeUnavailable",
                symbol: "lock", identifier: "hr-space-feature-unavailable"
            )
        }
    }

    private var account: some View {
        List {
            Section {
                Text(copy(context.employeeIdentity == .unlinked ? "space.unlinkedNotice" : "space.accountReview"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("hr-space-me-state")
            }
            Section {
                Picker(copy("shell.language"), selection: Binding(
                    get: { model.language },
                    set: { model.changeLanguage($0) }
                )) {
                    Text(copy("shell.languageEnglish")).tag(FiveAppLanguage.english)
                    Text(copy("shell.languageArabic")).tag(FiveAppLanguage.arabic)
                }
                Button(copy("shell.signOut"), role: .destructive) { model.signOut() }
                    .accessibilityIdentifier("shell-sign-out")
            }
        }
        .accessibilityIdentifier("hr-space-me")
    }

    private func reviewState(_ title: String, detail: String, symbol: String, identifier: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                Image(systemName: symbol)
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                Text(copy(title))
                    .font(Font.five.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(identifier)
                Text(copy(detail))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            .padding(CGFloat.five.screenMargin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.five.canvas)
    }

    private func copy(_ key: String) -> String {
        FiveLocalization.text(key, language: model.language)
    }
}
