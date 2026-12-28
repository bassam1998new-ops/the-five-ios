import CoreContracts
import CoreNetwork
import DesignSystem
import SwiftUI

struct ManagementHomePage: View {
    private let context: HRFeatureContext
    @State private var requests: ApprovalsModel
    @State private var overview: ManagementHomeOverviewModel

    init(context: HRFeatureContext) {
        self.context = context
        _requests = State(initialValue: ApprovalsModel(source: .inbox, context: context))
        _overview = State(initialValue: ManagementHomeOverviewModel(context: context))
    }

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: context.language)
    }

    private var showsRequests: Bool {
        context.can(.management(.requests))
    }

    var body: some View {
        // Keep the real List above its Sections; a tick changes the day, not the page identity.
        TimelineView(.everyMinute) { timeline in
            homeList(on: WorkplaceTime.day(of: timeline.date))
        }
        .task { await load() }
    }

    private func homeList(on day: String) -> some View {
        List {
            identity
            if showsRequests {
                needsYou
            }
            if overview.isAdmitted, overview.dashboard.problem?.kind != .notAvailable {
                dashboardSections(on: day)
            }
            links
        }
        .fiveBoardList()
        .refreshable { await load() }
        .accessibilityIdentifier("management-home")
    }

    @ViewBuilder
    private func dashboardSections(on day: String) -> some View {
        if let evaluated = overview.evaluatedDay, evaluated != day {
            Section(copy("home.overview")) {
                Text(copy("home.overviewStale"))
                    .accessibilityIdentifier("management-overview-stale")
                Button(LiveCopy.retry(context.language)) { Task { await overview.load() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        } else {
            if let value = overview.current(on: day) {
                ManagementHomeOverviewSections(model: overview, overview: value.overview)
            }
            ManagementDashboardSections(load: overview.dashboard, language: context.language, retry: overview.load)
        }
    }

    private var identity: some View {
        Section {
            Text(context.organizationName)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("management-workspace-name")
        }
    }

    private var needsYou: some View {
        Section(copy("home.needsYou")) {
            if requests.load.value == nil || requests.load.problem != nil {
                LiveStateView(requests.load, language: context.language, retry: reloadRequests) { _ in
                    EmptyView()
                }
            } else if requests.load.isLoading {
                ProgressView(FiveLocalization.text("common.loading", language: context.language))
            }
            if let items = requests.load.value {
                let actionable = items.filter { item in
                    if case let .payslipQuestion(question) = item {
                        return question.canReply
                    }
                    return item.canDecide
                }
                if requests.load.problem == nil, !requests.load.isLoading, context.isCurrent() {
                    waitingCard(count: actionable.count)
                } else {
                    Text(copy.format("home.loadedWaiting", copy.number(actionable.count)))
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("management-needs-you-count")
                }
                ForEach(actionable.prefix(3)) { item in
                    Button {
                        guard context.isCurrent(), requests.load.problem == nil,
                              !requests.load.isLoading else { return }
                        context.openManagementRequest(.inbox(item.id))
                    } label: {
                        ApprovalRow(item: item, language: context.language)
                    }
                    .buttonStyle(.plain)
                    .disabled(requests.load.problem != nil || requests.load.isLoading || !context.isCurrent())
                }
            }
            let needsLink = requests.load.value == nil || requests.load.problem != nil || requests.load.isLoading
            if needsLink || !context.isCurrent() {
                Button(copy("home.seeAll")) {
                    context.open(.management(.requests))
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("management-open-requests")
            }
        }
    }

    private func waitingCard(count: Int) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            Text(copy.format("home.loadedWaiting", copy.number(count)))
                .font(Font.five.numbers(Font.five.title))
                .foregroundStyle(Color.five.onPrimaryAction)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("management-needs-you-count")
            FiveButton(copy("home.seeAll"), role: .secondary) {
                context.open(.management(.requests))
            }
            .accessibilityIdentifier("management-open-requests")
        }
        .padding(CGFloat.five.space16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.five.primaryAction, in: FiveRadius.continuous(FiveRadius.card))
        .listRowBackground(Color.clear)
    }

    private func reloadRequests() async {
        await requests.reload()
    }

    private var links: some View {
        ForEach(ManagementLinks.groups(context.destinations), id: \.titleKey) { group in
            Section(copy(group.titleKey)) {
                ForEach(group.pages, id: \.self) { page in
                    Button {
                        context.open(page)
                    } label: {
                        FiveRecordRow(
                            FiveLocalization.text(page.entry.titleKey, language: context.language),
                            leading: .symbol(page.entry.symbol), showsChevron: true
                        )
                    }
                    .accessibilityIdentifier("management-link-\(page.entry.testName)")
                }
            }
        }
    }

    private func load() async {
        if showsRequests {
            await requests.reload()
        }
        if overview.isAdmitted {
            await overview.load()
        }
    }
}
