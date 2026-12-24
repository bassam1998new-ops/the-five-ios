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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CGFloat.five.space8) {
                FiveWebsiteWordmark(product: .hr, height: 24)
                Spacer(minLength: 0)
                spaceSelector(context)
                    .fixedSize(horizontal: true, vertical: false)
                accountMenu
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                HStack(spacing: CGFloat.five.space8) {
                    FiveWebsiteWordmark(product: .hr, height: 24)
                    Spacer(minLength: 0)
                    accountMenu
                }
                spaceSelector(context)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .background(Color.five.canvas)
    }

    @ViewBuilder
    private func spaceSelector(_ context: HRSpaceFeatureContext) -> some View {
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
                    Text(compactSpaceName(context.destination.space))
                        .font(Font.five.secondary.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(Font.five.hint)
                        .accessibilityHidden(true)
                }
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityLabel(copy("space.switch"))
            .accessibilityValue(spaceName(context.destination.space))
            .accessibilityIdentifier("hr-space-switch")
        } else {
            Text(compactSpaceName(context.destination.space))
                .font(Font.five.secondary.weight(.semibold))
                .accessibilityLabel(spaceName(context.destination.space))
                .accessibilityIdentifier("hr-space-current")
        }
    }

    private var accountMenu: some View {
        Menu {
            if model.availableSpaceDestinations.contains(.management(.tasks)) {
                Button {
                    model.openSpaceDestination(.management(.tasks))
                } label: {
                    Label(copy("space.myDay"), systemImage: "checklist")
                }
                .accessibilityIdentifier("hr-space-my-day")
            }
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
                    guard model.spaceFeatureContext()?.destination.shellTab != tab else { return }
                    if let first = model.availableSpaceDestinations.first(where: { $0.shellTab == tab }) {
                        model.openSpaceDestination(first)
                    }
                }
            )) {
                ForEach(tabs, id: \.self) { tab in
                    // A concrete host preserves every admitted native tab. Inactive
                    // tabs render no protected feature, model, native path or data.
                    ZStack {
                        Color.clear.accessibilityHidden(true)
                        if let selected = model.spaceFeatureContext(), selected.destination.shellTab == tab {
                            page(selected, routes: routes)
                        }
                    }
                    .tabItem { Label(copy(tab.titleKey), systemImage: tab.symbol) }
                    .tag(tab)
                }
            }
            .id(context.destination.space)
        }
    }

    private func page(_ context: HRSpaceFeatureContext, routes: [HRSpaceDestination]) -> some View {
        let siblings = routes.filter { $0.shellTab == context.destination.shellTab }
        return NavigationStack {
            content(context)
                .navigationTitle(copy(context.destination.shellTitleKey))
                .toolbar {
                    if shouldShowSiblingMenu(context, siblings: siblings) {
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
                                    .accessibilityIdentifier("hr-space-page-\(route.shellTitleKey)")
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
        .id(context.navigationEpoch)
    }

    private func shouldShowSiblingMenu(
        _ context: HRSpaceFeatureContext, siblings: [HRSpaceDestination]
    ) -> Bool {
        guard siblings.count > 1 else { return false }
        // The exact review Management Home exposes the separately granted Requests CTA.
        // Keep the native menu on Requests for Home, and whenever another sibling exists.
        let homeAndRequestsOnly = Set(siblings) == [.management(.home), .management(.requests)]
        if model.isFixture, context.destination == .management(.home), homeAndRequestsOnly {
            return false
        }
        return true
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

    private func compactSpaceName(_ space: HRSpace) -> String {
        switch space {
        case .management: copy("space.managementCompact")
        case .employee: copy(model.employeeSpaceIdentity == .unlinked ? "space.work" : "space.employeeCompact")
        }
    }

    private func copy(_ key: String) -> String {
        FiveLocalization.text(key, language: model.language)
    }
}

/// Native shared Home and the existing linked own Home/Leave views are platform-owned.
/// Every other admitted route is bound by the separate scoped feature composition.
@MainActor
struct HRSpaceReviewContent: View {
    let model: AppShellModel
    let context: HRSpaceFeatureContext

    var body: some View {
        switch context.destination {
        case .employee(.home):
            if case .linked = context.employeeIdentity {
                EmployeeHomeReadView(model: model.employee, arabic: model.language == .arabic)
            } else if context.employeeIdentity == .unlinked {
                sharedHome
            } else {
                HRSpaceFeatureUnavailableView(language: model.language)
            }
        case .employee(.leave):
            if context.ownEmployeeID != nil {
                OwnLeaveReadView(model: model.employee, arabic: model.language == .arabic)
            } else {
                HRSpaceFeatureUnavailableView(language: model.language)
            }
        default:
            HRSpaceFeatureUnavailableView(language: model.language)
        }
    }

    private var sharedHome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                Image(systemName: "person.crop.circle")
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                Text(copy("space.sharedHome"))
                    .font(Font.five.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hr-space-limited-home")
                Text(copy("space.unlinkedNotice"))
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

/// An inconsistent or retired feature binding never falls back to another account or route.
struct HRSpaceFeatureUnavailableView: View {
    let language: FiveAppLanguage

    var body: some View {
        VStack(spacing: CGFloat.five.space16) {
            Image(systemName: "lock")
                .font(.largeTitle)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            Text(FiveLocalization.text("shell.accessUnavailable", language: language))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("hr-space-feature-unavailable")
            Text(FiveLocalization.text("space.routeUnavailable", language: language))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        }
        .padding(CGFloat.five.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.five.canvas)
    }
}
