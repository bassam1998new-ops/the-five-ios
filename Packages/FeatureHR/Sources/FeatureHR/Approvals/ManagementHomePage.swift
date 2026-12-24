import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

struct ManagementHomePage: View {
    private let context: HRFeatureContext
    @State private var requests: ApprovalsModel
    @State private var dashboard = LiveLoad<ManagementDashboard>()

    init(context: HRFeatureContext) {
        self.context = context
        _requests = State(initialValue: ApprovalsModel(source: .inbox, context: context))
    }

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: context.language)
    }

    private var showsRequests: Bool {
        context.can(.management(.requests))
    }

    private var showsDashboard: Bool {
        context.features.contains("home")
    }

    var body: some View {
        List {
            identity
            if showsRequests {
                needsYou
            }
            if showsDashboard, dashboard.problem?.kind != .notAvailable {
                ManagementDashboardSections(load: dashboard, language: context.language, retry: loadDashboard)
            }
            links
        }
        .task { await load() }
        .refreshable { await load() }
        .accessibilityIdentifier("management-home")
    }

    private var identity: some View {
        Section {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy("home.title"))
                    .font(Font.five.sectionTitle)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(context.organizationName)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("management-workspace-name")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var needsYou: some View {
        Section(copy("home.needsYou")) {
            if requests.load.value == nil || requests.load.problem != nil {
                LiveStateView(requests.load, language: context.language, retry: reloadRequests) { _ in
                    EmptyView()
                }
            }
            if let items = requests.load.value {
                Text(items.isEmpty ? copy("inbox.empty") : copy.waiting(items.count))
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityIdentifier("management-needs-you-count")
                ForEach(items.prefix(3)) { item in
                    Button {
                        context.open(.management(.requests))
                    } label: {
                        ApprovalRow(item: item, language: context.language)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button(copy("home.seeAll")) {
                context.open(.management(.requests))
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("management-open-requests")
        }
    }

    private func reloadRequests() async {
        await requests.reload()
    }

    private var links: some View {
        ForEach(ManagementLinks.groups(context.destinations), id: \.titleKey) { group in
            Section(copy(group.titleKey)) {
                ForEach(group.pages, id: \.self) { page in
                    Button {
                        context.open(.management(page))
                    } label: {
                        Label(
                            FiveLocalization.text(ManagementLinks.titleKey(page), language: context.language),
                            systemImage: ManagementLinks.symbol(page)
                        )
                        .foregroundStyle(Color.five.ink)
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
                    }
                    .accessibilityIdentifier("management-link-\("\(page)".lowercased())")
                }
            }
        }
    }

    private func load() async {
        if showsRequests {
            await requests.reload()
        }
        if showsDashboard {
            await loadDashboard()
        }
    }

    private func loadDashboard() async {
        let problem = await dashboard.load { [context] in await context.api.managementDashboard(context.scope) }
        if let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }
}
