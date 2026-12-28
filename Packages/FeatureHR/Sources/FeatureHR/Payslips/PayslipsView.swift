import CoreNetwork
import DesignSystem
import SwiftUI

public struct PayslipsView: View {
    @State private var model: PayslipsModel
    @State private var opened: UUID?
    @Environment(\.scenePhase) private var scenePhase

    public init(context: HRFeatureContext) {
        _model = State(initialValue: PayslipsModel(context: context))
    }

    private var copy: PayslipsCopy {
        PayslipsCopy(language: model.context.language)
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                LiveStateView(
                    model.payslips, language: model.context.language, retry: { await model.load() },
                    content: { list($0) }
                )
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { AmountPrivacyButton(copy: copy) }
        }
        .task {
            await model.load()
            restoreOwnSelection()
        }
        .onChange(of: opened) { _, selection in model.context.notePayslipSelection(selection) }
        .refreshable { await model.load() }
        .navigationDestination(item: $opened) { id in
            PayslipDetailView(model: model, id: id)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // The owner also retires its copy if the navigation detail is covered by Quick Look.
            if phase == .background { model.retireForBackground() }
        }
    }

    private func restoreOwnSelection() {
        let context = model.context
        guard context.isCurrent(), let id = context.requestedPayslipID, context.consumeRequestedPayslip(id),
              model.payslips.problem == nil, !model.payslips.isLoading,
              model.payslips.value?.contains(where: { $0.id == id }) == true else { return }
        opened = id
    }

    @ViewBuilder
    private func list(_ payslips: [PayslipSummary]) -> some View {
        if let latest = payslips.first {
            FiveSectionHeading(copy.text("list.latest"))
                .frame(maxWidth: .infinity, alignment: .leading)
            LatestPayslipCard(payslip: latest, copy: copy) { opened = latest.id }
            if payslips.count > 1 {
                FiveSectionHeading(copy.text("list.previous"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                EmployeeBoardCard {
                    ForEach(Array(payslips.dropFirst())) { payslip in
                        PayslipRow(payslip: payslip, copy: copy) { opened = payslip.id }
                        if payslip.id != payslips.last?.id { Divider() }
                    }
                }
            }
        } else {
            EmployeeBoardCard {
                EmployeeNote(text: copy.text("list.empty"))
                    .accessibilityIdentifier("payslips-empty")
            }
        }
    }
}
