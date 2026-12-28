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
                summary(hub)
                active(hub)
                recent(hub)
            }
        }
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $selected) { id in
            PayrollRunView(context: model.context, id: id)
        }
        .accessibilityIdentifier("payroll-overview")
    }

    private func summary(_ hub: PayrollHub) -> some View {
        Section(copy("overview.summary")) {
            FinanceFact(label: copy("overview.enrolled"), value: copy.number(hub.enrolled))
            FinanceFact(label: copy("overview.review"), value: copy.number(hub.waitingForReview))
            FinanceFact(label: copy("overview.approval"), value: copy.number(hub.waitingForApproval))
            FinanceFact(
                label: copy("overview.payDay"),
                value: hub.payDay.map { copy.format("overview.payDay.value", copy.number($0)) }
                    ?? copy("overview.notSet")
            )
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
        Section(copy("overview.active")) {
            if let run = hub.activeRun {
                PayrollRunRow(run: run, copy: copy) { selected = run.id }
            } else {
                EmployeeNote(text: copy("overview.noActive"))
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
