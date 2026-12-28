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
        if let space = model.space(in: workspace), let lease = model.featureRetirement(in: workspace, space: space) {
            SpaceView(
                model: model, workspace: workspace, space: space, spaceLease: lease,
                destinations: model.destinations(in: workspace, space: space)
            )
            .id(lease.id)
        } else {
            AccessUnverifiedView(model: model, knownDenial: model.isCurrentWorkspace(workspace))
        }
    }
}

struct SpaceView: View {
    let model: AppModel
    let workspace: Workspace
    let space: HRSpace
    let spaceLease: HRFeatureRetirement
    let destinations: [HRSpaceDestination]

    @State private var tab: HRSpaceTab?
    @State private var showsSpacePicker = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var paths: [HRSpaceTab: [HRSpaceDestination]] = [:]

    private var tabs: [HRSpaceTab] {
        HRSpaceTab.ordered(for: space).filter { tab in destinations.contains { $0.entry.tab == tab } }
    }

    var body: some View {
        TabView(selection: Binding<HRSpaceTab>(
            get: { tab ?? tabs.first ?? .home }, set: { target in select(target) }
        )) {
            ForEach(tabs, id: \.self) { tab in
                NavigationStack(path: Binding(get: { paths[tab] ?? [] }, set: { setPath($0, for: tab) })) {
                    root(of: tab)
                        .toolbar {
                            if (self.tab ?? tabs.first) == tab, current(spaceLease) { toolbar }
                        }
                        .navigationDestination(for: HRSpaceDestination.self) { destination in
                            page(destination)
                        }
                }
                .toolbarBackground(Color.five.surface, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
                .tabItem { Label(title(of: tab), systemImage: tab.symbol) }
                .tag(tab)
            }
        }
        .tint(Color.five.primaryAction)
        .background(Color.five.canvas)
        .safeAreaInset(edge: .top, spacing: 0) { updateNotice }
        .sheet(isPresented: pickerPresentation) { spacePicker }
        .onAppear {
            if current(spaceLease), let arrival = model.takeArrival() {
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
            HRSpaceDirectory(destinations: members(of: tab), language: model.language, usesTiles: tab == .more)
                .navigationTitle(copy(tab.titleKey))
        }
    }

    @ViewBuilder
    private func page(_ destination: HRSpaceDestination) -> some View {
        let lease = model.featureRetirement(in: workspace, space: space, destination: destination)
        if let lease, current(lease), model.destinations(in: workspace, space: space).contains(destination) {
            let pageContext = context(lease: lease, destination: destination)
            let dossier = destination == .management(.people)
                ? model.personDossierAdmission(in: workspace, space: space) : nil
            let billing = destination == .management(.settings) ? model
                .billingAdmission(in: workspace, space: space) : nil
            let content = HRFeaturePages.page(
                destination, context: pageContext,
                checkinFlow: destination == .employee(.checkIn) ? model.checkinFlow(in: workspace) : nil,
                personDossierAdmission: dossier, billingAdmission: billing
            )
            .navigationTitle(copy(destination.entry.titleKey))
            .navigationBarTitleDisplayMode(rootPage(of: destination.entry.tab) == destination ? .automatic : .inline)
            if destination == .management(.requests) || destination == .management(.home) {
                content.id(pageContext.payslipQuestionStore?.id ?? lease.id).id(lease.id)
            } else if destination == .management(.attendance) {
                content.id(pageContext.shiftTemplateStore?.id ?? lease.id).id(lease.id)
            } else if destination == .management(.candidates) || destination == .management(.hiringPipeline) {
                content.id(pageContext.interviewIntentStore?.id ?? lease.id).id(lease.id)
            } else if destination == .management(.people) {
                content.id(dossier?.id ?? lease.id).id(lease.id)
            } else if destination == .management(.settings) {
                content.id(billing?.id ?? lease.id).id(lease.id)
            } else {
                content.id(lease.id)
            }
        } else if current(spaceLease), destinations.contains(destination) {
            // Native TabView needs a concrete host for every admitted tab. An inactive route
            // has no protected models, requests, data or actions mounted behind it.
            Color.clear.navigationTitle(copy(destination.entry.titleKey))
        } else if model.isCurrentWorkspace(workspace) {
            LiveProblemView(problem: APIProblem(.denied), language: model.language, retry: model.confirmAccess)
        } else {
            AccessUnverifiedView(model: model)
        }
    }

    private func current(_ lease: HRFeatureRetirement) -> Bool {
        !lease.isRetired && !spaceLease.isRetired
            && model.featureRetirement(in: workspace, space: space) === spaceLease
    }

    private func context(lease: HRFeatureRetirement, destination: HRSpaceDestination? = nil) -> HRFeatureContext {
        let permits: @MainActor () -> Bool = { current(lease) }
        return HRFeatureContext(
            scope: workspace.scope, api: model.api, space: space, organizationName: workspace.organizationName,
            employeeID: workspace.employeeID, destinations: Set(destinations), everywhere: everywhere,
            features: workspace.features, capabilities: model.capabilities(in: workspace), language: model.language,
            open: { if permits() { open($0) } }, report: { if permits() { model.report($0) } },
            account: HRAccountActions(
                setLanguage: { if permits() { model.language = $0 } }, signOut: { if permits() { model.signOut() } },
                appearance: model.appearance, setAppearance: { if permits() { model.appearance = $0 } },
                screenLock: model.screenLock, sendPasswordLink: {
                    guard permits() else { throw AuthWorkflowFailure.accessDenied }
                    try await model.sendPasswordLink(to: $0)
                }, openDeletion: { if permits() { model.openAccountDeletion(in: workspace, space: space) } }
            ),
            checkin: model.checkinDevice, payslipQuestionStore: model.payslipQuestionStore(in: workspace, space: space),
            shiftTemplateStore: model.shiftTemplateStore(in: workspace, space: space),
            interviewIntentStore: model.interviewIntentStore(in: workspace, space: space),
            authorityRevision: workspace.authorityRevision, admission: permits, retirement: lease,
            refreshConfiguration: { if permits() { await model.activate() } },
            payslipPDFAvailability: space == .employee ? model.payslipAvailability : nil,
            approvalIntentStore: model.approvalIntentStore(in: workspace, space: space),
            managementRequestArrival: model.pendingManagementRequest?.destination == destination ? model
                .pendingManagementRequest : nil,
            openManagementRequest: { if permits() { openManagementRequest($0) } },
            consumeManagementRequest: {
                permits() && destination == $0.destination && model.consumeManagementRequest($0)
            },
            requestedPayslipID: destination == .employee(.payslips) ? model.pendingPayslip : nil,
            consumeRequestedPayslip: {
                permits() && destination == .employee(.payslips) && model.consumeRequestedPayslip($0)
            },
            notePayslipSelection: {
                if permits(), destination == .employee(.payslips) {
                    model.noteOwnPayslipSelection($0, in: workspace, lease: lease)
                }
            }
        )
    }

    private var context: HRFeatureContext {
        context(lease: spaceLease)
    }

    private var everywhere: Set<HRSpaceDestination> {
        Set(model.spaces(in: workspace).flatMap { model.destinations(in: workspace, space: $0) })
    }

    private func select(_ target: HRSpaceTab) {
        guard tabs.contains(target), current(spaceLease), model.activatePage(
            paths[target]?.last ?? rootPage(of: target), in: workspace, space: space, lease: spaceLease
        ) else { return }
        tab = target
    }

    private func setPath(_ path: [HRSpaceDestination], for target: HRSpaceTab) {
        guard current(spaceLease), path.allSatisfy({ members(of: target).contains($0) }) else { return }
        if (tab ?? tabs.first) == target {
            guard model.activatePage(
                path.last ?? rootPage(of: target), in: workspace, space: space, lease: spaceLease
            ) else { return }
        }
        paths[target] = path
    }

    private func openManagementRequest(_ request: ManagementRequestRoute) {
        guard let target = model.prepareManagementRequest(request, in: workspace) else { return }
        if target.space == space { open(target, renew: true) }
    }

    private func open(_ destination: HRSpaceDestination, renew: Bool = false) {
        guard current(spaceLease) else { return }
        guard model.destinations(in: workspace, space: space).contains(destination) else {
            model.open(destination, in: workspace)
            return
        }
        let target = destination.entry.tab
        guard model.activatePage(destination, in: workspace, space: space, lease: spaceLease, renew: renew)
        else { return }
        paths[target] = rootPage(of: target) == destination ? [] : [destination]
        tab = target
    }

    private func title(of tab: HRSpaceTab) -> String {
        guard tab != .home, let destination = rootPage(of: tab) else { return copy(tab.titleKey) }
        return copy(destination.entry.titleKey)
    }
}

private extension SpaceView {
    // MARK: Toolbar

    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { leadingChrome }
        if SearchModel.isAvailable(context) {
            ToolbarItem(placement: .topBarTrailing) {
                HRSearchButton(context: context, dossier: model.personDossierAdmission(in: workspace, space: space))
            }
        }
        ToolbarItem(placement: .topBarTrailing) { HRNotificationsButton(context: context) }
        ToolbarItem(placement: .topBarTrailing) { accountMenu }
    }

    var leadingChrome: some View {
        HStack(spacing: CGFloat.five.space4) {
            if !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    FiveWebsiteWordmark(product: .hr, height: 14)
                    FiveWebsiteCompactMark(width: 32)
                    Color.clear.frame(width: 0, height: 0)
                }
                .accessibilityHidden(true)
            }
            spaceMenu.layoutPriority(1)
        }
    }

    @ViewBuilder
    var spaceMenu: some View {
        if model.spaces(in: workspace).count > 1 {
            Button {
                if current(spaceLease) { showsSpacePicker = true }
            } label: {
                HStack(spacing: CGFloat.five.space4) {
                    Text(shortName(space))
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .font(Font.five.secondary.weight(.semibold))
                .foregroundStyle(Color.five.badgeAccentFg)
                .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityLabel(copy("space.switch"))
            .accessibilityValue(name(space))
            .accessibilityIdentifier("hr-space-switch")
        }
    }

    var pickerPresentation: Binding<Bool> {
        Binding(
            get: { showsSpacePicker && current(spaceLease) && model.spaces(in: workspace).count > 1 },
            set: { showsSpacePicker = $0 }
        )
    }

    @ViewBuilder
    var spacePicker: some View {
        if current(spaceLease), model.spaces(in: workspace).count > 1 {
            HRSpacePickerSheet(
                spaces: model.spaces(in: workspace), selected: space, organizationName: workspace.organizationName,
                title: copy("space.switch"), currentLabel: workspaceCopy("space.current"),
                cancelLabel: copy("common.cancel"),
                name: { name($0) },
                onSelect: { option in
                    showsSpacePicker = false
                    guard current(spaceLease), model.spaces(in: workspace).contains(option) else { return }
                    model.choose(option, in: workspace)
                },
                onCancel: { showsSpacePicker = false }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(FiveRadius.sheetCard)
        }
    }

    var accountMenu: some View {
        Menu {
            Section(workspace.organizationName) {
                Button(copy("shell.languageEnglish")) { if current(spaceLease) { model.language = .english } }
                Button(copy("shell.languageArabic")) { if current(spaceLease) { model.language = .arabic } }
            }
            Button(copy("shell.signOut"), role: .destructive) { if current(spaceLease) { model.signOut() } }
                .accessibilityIdentifier("shell-sign-out")
        } label: {
            Image(systemName: "person.crop.circle")
                .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityLabel(copy("shell.account"))
        .accessibilityIdentifier("hr-space-account")
    }

    @ViewBuilder
    var updateNotice: some View {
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

    func name(_ space: HRSpace) -> String {
        switch space {
        case .management: copy("space.management")
        case .employee: copy(workspace.employeeID == nil ? "space.work" : "space.employee")
        }
    }

    func shortName(_ space: HRSpace) -> String {
        switch space {
        case .management: copy("space.managementCompact")
        case .employee: copy(workspace.employeeID == nil ? "space.work" : "space.employeeCompact")
        }
    }

    func copy(_ key: String) -> String {
        FiveLocalization.text(key, language: model.language)
    }

    func workspaceCopy(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: model.language, table: "Workspace")
    }
}
