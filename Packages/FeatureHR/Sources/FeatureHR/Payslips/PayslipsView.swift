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
        .background(Color.five.grouped)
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
        if payslips.isEmpty {
            EmployeeCard(title: nil) {
                EmployeeNote(text: copy.text("list.empty"))
                    .accessibilityIdentifier("payslips-empty")
            }
        } else {
            ForEach(payslips) { payslip in
                EmployeeCard(title: nil) {
                    PayslipRow(payslip: payslip, copy: copy) { opened = payslip.id }
                }
            }
        }
    }
}
