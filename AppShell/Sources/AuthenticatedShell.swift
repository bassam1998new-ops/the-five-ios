import CoreContracts
import CoreEntitlements
import DesignSystem
import SwiftUI

/// Mount only while the session owner has an authorized identity. The caller owns
/// verified entitlement loading, feature models and sign-out; this view never invents them.
struct AuthenticatedShell<Content: View>: View {
    @Binding var router: AppRouter
    let language: FiveAppLanguage
    let onRefresh: (EntitlementRefresh) -> Void
    let onSignOut: () -> Void
    let onLanguageChange: (FiveAppLanguage) -> Void
    @ViewBuilder let content: (AppRoute) -> Content
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch router.shellState() {
            case .ready:
                if let selection = router.visibleRoute() {
                    productShell(selection: selection)
                } else {
                    accessState(.unavailable)
                }
            case let state:
                accessState(state)
            }
        }
        .environment(\.locale, language.locale)
        .environment(\.layoutDirection, language.layoutDirection)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                router.invalidate()
            } else if phase == .active {
                refresh()
            }
        }
        .task(id: router.refreshDeadline) {
            guard let deadline = router.refreshDeadline else {
                return
            }
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                guard !Task.isCancelled else {
                    return
                }
                router.expire()
            } catch {
                // A new scope, refresh or view lifetime cancelled this expiry timer.
            }
        }
        .onOpenURL { _ in
            router.refuseUnverifiedLink()
        }
        .alert(copy("shell.restrictedRoute"), isPresented: Binding(
            get: { router.refusedRoute },
            set: { presented in
                if !presented {
                    router.dismissRefusal()
                }
            }
        )) {
            Button(copy("shell.dismiss"), role: .cancel) {
                router.dismissRefusal()
            }
        }
    }

    private func productShell(selection: AppRoute) -> some View {
        VStack(spacing: 0) {
            productHeader
            Divider()
            TabView(selection: Binding(
                get: { router.visibleRoute() ?? selection },
                set: { route in router.open(route) }
            )) {
                ForEach(router.availableRoutes(), id: \.self) { route in
                    NavigationStack {
                        if route == .account {
                            account
                        } else {
                            content(route)
                        }
                    }
                    .tabItem {
                        Label(tabTitle(route), systemImage: tabSymbol(route))
                    }
                    .tag(route)
                }
            }
            .id(router.navigationEpoch)
        }
        .background(Color.five.canvas)
    }

    private var productHeader: some View {
        HStack {
            ProductSwitcher(
                model: FiveProductSwitcherModel(
                    products: router.availableProducts().map(productItem),
                    currentProductID: router.currentProduct?.rawValue
                ),
                brandTitle: "The Five",
                standaloneTitle: "The Five",
                switchTitle: copy("shell.switchProduct"),
                onSelect: { item in
                    guard let product = ProductID(rawValue: item.id) else {
                        return
                    }
                    router.open(.product(product))
                },
                customHeader: { item in
                    AnyView(FiveWebsiteWordmark(
                        product: item.id == ProductID.hr.rawValue ? .hr : .workplace,
                        height: 24
                    ))
                }
            )
            Spacer(minLength: 0)
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .background(Color.five.canvas)
        .accessibilityIdentifier("shell-product-header")
    }

    private var account: some View {
        List {
            Section {
                languageChoice
            }
            Section {
                Button(copy("shell.signOut"), role: .destructive, action: signOut)
                    .accessibilityIdentifier("shell-sign-out")
            }
        }
        .navigationTitle(copy("shell.account"))
    }

    private var languageChoice: some View {
        Picker(copy("shell.language"), selection: Binding(
            get: { language },
            set: { onLanguageChange($0) }
        )) {
            Text(copy("shell.languageEnglish")).tag(FiveAppLanguage.english)
            Text(copy("shell.languageArabic")).tag(FiveAppLanguage.arabic)
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("shell-language")
    }

    private func accessState(_ state: AuthenticatedShellState) -> some View {
        VStack(spacing: CGFloat.five.space12) {
            if state == .loading {
                ProgressView()
                Text(copy("shell.accessLoading"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("shell-state-loading")
            } else {
                Image(systemName: state == .noProduct ? "lock" : "exclamationmark.circle")
                    .font(.largeTitle)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                Text(copy(state == .noProduct ? "shell.noProduct" : "shell.accessUnavailable"))
                    .font(Font.five.headline)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(state == .noProduct ? "shell-state-no-product" : "shell-state-unavailable")
                if state != .signedOut {
                    Button(action: refresh) {
                        Text(copy("shell.retry"))
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("shell-retry")
                }
            }
            if state != .signedOut {
                Button(role: .destructive, action: signOut) {
                    Text(copy("shell.signOut"))
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("shell-sign-out")
            }
        }
        .padding(CGFloat.five.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.five.ink)
        .background(Color.five.canvas)
    }

    private func refresh() {
        if let ticket = router.beginRefresh() {
            onRefresh(ticket)
        }
    }

    private func signOut() {
        // Remove all protected screens before awaiting remote completion.
        router.setScope(nil)
        onSignOut()
    }

    private func productItem(_ product: ProductID) -> FiveProductItem {
        FiveProductItem(
            id: product.rawValue,
            name: copy(product == .hr ? "shell.product.hr" : "shell.product.workplace"),
            shortDescription: "",
            tint: Color.five.ink,
            isVisible: true,
            isEnabled: true,
            isLocked: false
        )
    }

    private func tabTitle(_ route: AppRoute) -> String {
        switch route {
        case .destination(_, .home): copy("shell.home")
        case .destination(_, .ownLeave): copy("shell.leave")
        case .account: copy("shell.account")
        case .product: copy("shell.home")
        }
    }

    private func tabSymbol(_ route: AppRoute) -> String {
        switch route {
        case .destination(_, .home), .product: "house"
        case .destination(_, .ownLeave): "calendar"
        case .account: "person.crop.circle"
        }
    }

    private func copy(_ key: String) -> String {
        FiveLocalization.text(key, language: language)
    }
}
