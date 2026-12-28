import CoreContracts
import CoreNetwork
import DesignSystem
import FeatureHR
import SwiftUI

/// The signed-in app: one space at a time, native tabs, and each tab keeps its own place.
struct WorkspaceView: View {
    let model: AppModel
    let workspace: Workspace

    var body: some View {
        if let space = model.space(in: workspace) {
            SpaceView(
                model: model, workspace: workspace, space: space,
                destinations: model.destinations(in: workspace, space: space)
            )
            .id(space)
        } else {
            AccessUnverifiedView(model: model, knownDenial: model.isCurrentWorkspace(workspace))
        }
    }
}

struct SpaceView: View {
    let model: AppModel
    let workspace: Workspace
    let space: HRSpace
    let destinations: [HRSpaceDestination]

    @State private var tab: HRSpaceTab?
    @State private var paths: [HRSpaceTab: [HRSpaceDestination]] = [:]

    private var tabs: [HRSpaceTab] {
        HRSpaceTab.ordered(for: space).filter { tab in destinations.contains { $0.entry.tab == tab } }
    }

    var body: some View {
        TabView(selection: Binding(get: { tab ?? tabs.first ?? .home }, set: { tab = $0 })) {
            ForEach(tabs, id: \.self) { tab in
                NavigationStack(path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })) {
                    root(of: tab)
                        .toolbar { toolbar }
                        .navigationDestination(for: HRSpaceDestination.self) { destination in
                            page(destination)
                        }
                }
                .tabItem { Label(title(of: tab), systemImage: tab.symbol) }
                .tag(tab)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { updateNotice }
        .onAppear {
            if let arrival = model.takeArrival() {
                open(arrival)
            }
        }
    }

    private func members(of tab: HRSpaceTab) -> [HRSpaceDestination] {
        destinations.filter { $0.entry.tab == tab }
    }

    /// Home, Me and a tab with one page open that page. Other tabs list their pages.
    private func rootPage(of tab: HRSpaceTab) -> HRSpaceDestination? {
        let members = members(of: tab)
        if tab == .home {
            return members.first
        }
        return members.count == 1 ? members.first : nil
    }

    @ViewBuilder
    private func root(of tab: HRSpaceTab) -> some View {
        if let destination = rootPage(of: tab) {
            page(destination)
        } else {
            List(members(of: tab), id: \.self) { destination in
                NavigationLink(value: destination) {
                    FiveTileLabel(
                        copy(destination.entry.titleKey), systemName: destination.entry.symbol, tint: destination.tint
                    )
                }
                .accessibilityIdentifier("hr-space-page-\(destination.entry.titleKey)")
            }
            .navigationTitle(copy(tab.titleKey))
        }
    }

    @ViewBuilder
    private func page(_ destination: HRSpaceDestination) -> some View {
        if model.destinations(in: workspace, space: space).contains(destination) {
            let context = context
            let content = HRFeaturePages.page(destination, context: context)
                .navigationTitle(copy(destination.entry.titleKey))
            if destination == .management(.requests) || destination == .management(.home) {
                // Recreate only question-bearing page models when their scope-bound store is retired.
                content.id(context.payslipQuestionStore?.id ?? context.scope.generation)
            } else if destination == .management(.attendance) {
                // A retired store must not remain captured by the team's stateful page.
                content.id(context.shiftTemplateStore?.id ?? context.scope.generation)
            } else {
                content
            }
        } else if model.isCurrentWorkspace(workspace) {
            LiveProblemView(problem: APIProblem(.denied), language: model.language, retry: model.confirmAccess)
        } else {
            AccessUnverifiedView(model: model)
        }
    }

    private var context: HRFeatureContext {
        HRFeatureContext(
            scope: workspace.scope, api: model.api, space: space, organizationName: workspace.organizationName,
            employeeID: workspace.employeeID, destinations: Set(destinations), everywhere: everywhere,
            features: workspace.features,
            capabilities: model.capabilities(in: workspace),
            language: model.language, open: open, report: { model.report($0) },
            account: HRAccountActions(
                setLanguage: { model.language = $0 }, signOut: { model.signOut() },
                appearance: model.appearance, setAppearance: { model.appearance = $0 },
                screenLock: model.screenLock, sendPasswordLink: { try await model.sendPasswordLink(to: $0) },
                openDeletion: { model.openAccountDeletion(in: workspace, space: space) }
            ),
            checkin: model.checkinDevice, payslipQuestionStore: model.payslipQuestionStore(in: workspace, space: space),
            shiftTemplateStore: model.shiftTemplateStore(in: workspace, space: space)
        )
    }

    private var everywhere: Set<HRSpaceDestination> {
        Set(model.spaces(in: workspace).flatMap { model.destinations(in: workspace, space: $0) })
    }

    private func open(_ destination: HRSpaceDestination) {
        guard model.destinations(in: workspace, space: space).contains(destination) else {
            model.open(destination, in: workspace)
            return
        }
        let target = destination.entry.tab
        paths[target] = rootPage(of: target) == destination ? [] : [destination]
        tab = target
    }

    private func title(of tab: HRSpaceTab) -> String {
        guard tab != .home, let destination = rootPage(of: tab) else { return copy(tab.titleKey) }
        return copy(destination.entry.titleKey)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { spaceMenu }
        if SearchModel.isAvailable(context) {
            ToolbarItem(placement: .topBarTrailing) { HRSearchButton(context: context) }
        }
        ToolbarItem(placement: .topBarTrailing) { HRNotificationsButton(context: context) }
        ToolbarItem(placement: .topBarTrailing) { accountMenu }
    }

    @ViewBuilder
    private var spaceMenu: some View {
        let spaces = model.spaces(in: workspace)
        if spaces.count > 1 {
            Menu {
                ForEach(spaces, id: \.self) { option in
                    Button {
                        model.choose(option, in: workspace)
                    } label: {
                        if option == space {
                            Label(name(option), systemImage: "checkmark")
                        } else {
                            Text(name(option))
                        }
                    }
                    .accessibilityIdentifier(option == .management ? "hr-space-management" : "hr-space-employee")
                }
            } label: {
                // Not a Label: a toolbar shows only the icon of one.
                HStack(spacing: CGFloat.five.space4) {
                    Text(shortName(space))
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .font(Font.five.secondary.weight(.semibold))
                .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityLabel(copy("space.switch"))
            .accessibilityValue(name(space))
            .accessibilityIdentifier("hr-space-switch")
        }
    }

    private var accountMenu: some View {
        Menu {
            Section(workspace.organizationName) {
                Button(copy("shell.languageEnglish")) { model.language = .english }
                Button(copy("shell.languageArabic")) { model.language = .arabic }
            }
            Button(copy("shell.signOut"), role: .destructive) { model.signOut() }
                .accessibilityIdentifier("shell-sign-out")
        } label: {
            Image(systemName: "person.crop.circle")
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityLabel(copy("shell.account"))
        .accessibilityIdentifier("hr-space-account")
    }

    @ViewBuilder
    private var updateNotice: some View {
        if let url = model.recommendedUpdate {
            HStack(spacing: CGFloat.five.space12) {
                Text(workspaceCopy("gate.recommended"))
                    .font(Font.five.secondary)
                Spacer(minLength: 0)
                Link(workspaceCopy("gate.update.action"), destination: url)
                    .font(Font.five.secondary.weight(.semibold))
                    .frame(minHeight: CGFloat.five.minTapTarget)
                Button(workspaceCopy("gate.later")) { model.dismissUpdate() }
                    .font(Font.five.secondary)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .foregroundStyle(Color.five.ink)
            .padding(.horizontal, CGFloat.five.screenMargin)
            .background(Color.five.grouped)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("app-update-notice")
        }
    }

    // MARK: Copy

    private func name(_ space: HRSpace) -> String {
        switch space {
        case .management: copy("space.management")
        case .employee: copy(workspace.employeeID == nil ? "space.work" : "space.employee")
        }
    }

    private func shortName(_ space: HRSpace) -> String {
        switch space {
        case .management: copy("space.managementCompact")
        case .employee: copy(workspace.employeeID == nil ? "space.work" : "space.employeeCompact")
        }
    }

    private func copy(_ key: String) -> String {
        FiveLocalization.text(key, language: model.language)
    }

    private func workspaceCopy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: model.language, table: "Workspace")
    }
}
