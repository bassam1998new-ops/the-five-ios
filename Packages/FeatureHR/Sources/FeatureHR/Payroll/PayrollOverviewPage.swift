import CoreContracts
import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

@MainActor
@Observable
final class PayrollOverviewModel {
    let context: HRFeatureContext
    let hub = LiveLoad<PayrollHub>()
    @ObservationIgnored private let session: PayrollSession

    init(context: HRFeatureContext) {
        self.context = context
        session = PayrollSession.of(context)
        session.follow { [weak self] in self?.hub.retire(APIProblem(.notAvailable)) }
    }

    func load() async {
        guard session.isCurrent, context.has(.payroll) else { return }
        let problem = await hub.load(fresh: true) { await session.read.hub() }
        guard session.isCurrent, context.has(.payroll), !Task.isCancelled else { return }
        if context.payrollProblem(problem) {
            session.retire()
            hub.retire(problem)
        }
    }
}

struct PayrollOverviewPage: View {
    @State private var model: PayrollOverviewModel
    @State private var selected: UUID?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(context: HRFeatureContext) {
        _model = State(initialValue: PayrollOverviewModel(context: context))
    }

    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if model.hub.value == nil || model.hub.problem != nil {
                LiveStateView(model.hub, language: copy.language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
            if let hub = model.hub.value {
                active(hub)
                summary(hub)
                latestPaid(hub)
                recent(hub)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { id in
            PayrollRunView(context: model.context, id: id)
        }
        .accessibilityIdentifier("payroll-overview")
    }

    private func summary(_ hub: PayrollHub) -> some View {
        Section {
            LazyVGrid(columns: metricColumns, spacing: CGFloat.five.space12) {
                FiveMetricTile(copy("overview.enrolled"), value: copy.number(hub.enrolled))
                FiveMetricTile(copy("overview.review"), value: copy.number(hub.waitingForReview))
                FiveMetricTile(copy("overview.approval"), value: copy.number(hub.waitingForApproval))
                FiveMetricTile(
                    copy("overview.payDay"),
                    value: hub.payDay.map(copy.number) ?? copy("overview.notSet")
                )
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } header: {
            FiveSectionHeading(copy("overview.summary"))
        }
    }

    private var metricColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: CGFloat.five.space12, alignment: .top),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
    }

    private func latestPaid(_ hub: PayrollHub) -> some View {
        Section {
            if let net = hub.latestPaidNet {
                AmountRow(
                    label: copy("overview.latestPaid"), amount: net, currency: hub.currency, copy: copy.amounts
                )
            } else {
                FinanceFact(label: copy("overview.latestPaid"), value: copy("overview.nonePaid"))
            }
        }
    }

    private func active(_ hub: PayrollHub) -> some View {
        Section {
            if let run = hub.activeRun {
                FiveSurface {
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        FiveRecordRow(copy("overview.active"), leading: .symbol("creditcard")) {
                            FiveStatusBadge(kind: run.status.badge, label: copy.status(run.status))
                        }
                        Text(copy.month(run.period))
                            .font(Font.five.title)
                            .foregroundStyle(Color.five.ink)
                            .accessibilityAddTraits(.isHeader)
                        EmployeeNote(text: copy.people(run.people))
                        if let day = hub.payDay {
                            EmployeeNote(text: copy.format("overview.payDay.value", copy.number(day)))
                        }
                        AmountText(amount: run.net, currency: run.currency, copy: copy.amounts, font: .five.largeTitle)
                        EmployeeNote(text: copy("amount.net"))
                        FiveButton(copy("create.open")) { selected = run.id }
                            .accessibilityIdentifier("payroll-run-row")
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            } else {
                FiveSectionHeading(copy("overview.active"))
                FiveEmptyRow(systemName: "creditcard", text: copy("overview.noActive"))
            }
        }
    }

    private func recent(_ hub: PayrollHub) -> some View {
        Section(copy("overview.recent")) {
            if hub.recent.isEmpty {
                EmployeeNote(text: copy("runs.empty"))
            }
            ForEach(hub.recent) { run in
                PayrollRunRow(run: run, copy: copy) { selected = run.id }
            }
            if model.context.can(.management(.payrollRuns)) {
                Button(copy("overview.allRuns")) { model.context.open(.management(.payrollRuns)) }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("payroll-all-runs")
            }
        }
    }
}
