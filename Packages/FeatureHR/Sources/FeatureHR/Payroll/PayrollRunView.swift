import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollRunView: View {
    @State private var model: PayrollRunModel
    @State private var person: UUID?
    @State private var deliveryOpened = false

    init(context: HRFeatureContext, id: UUID) {
        _model = State(initialValue: PayrollRunModel(context: context, id: id))
    }

    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if model.detail.value == nil || model.detail.problem != nil {
                LiveStateView(model.detail, language: copy.language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
            if let run = model.detail.value {
                header(run)
                PayrollStepSection(model: model, copy: copy)
                totals(run)
                history(run)
                PayrollRowsSection(model: model, copy: copy) { person = $0 }
                PayrollDeliverySection(model: model, copy: copy) { deliveryOpened = true }
                PayrollExportSection(model: model, copy: copy)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(model.detail.value.map { copy.format("run.title", copy.month($0.period)) } ?? "")
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .searchable(text: $model.search, prompt: copy("run.search"))
        .task {
            model.write.clear()
            model.change.clear()
            await model.load()
        }
        .refreshable { await model.load() }
        .navigationDestination(item: $person) { id in
            PayrollPersonView(model: model, lineID: id, copy: copy)
        }
        .navigationDestination(isPresented: $deliveryOpened) {
            PayrollDeliveryTriagePage(model: model)
        }
        .sheet(isPresented: Binding(get: { model.asking != nil }, set: {
            if !$0 {
                model.asking = nil
            }
        })) {
            if let action = model.asking, let run = model.detail.value {
                PayrollConfirmView(model: model, action: action, run: run, copy: copy)
            }
        }
        .sheet(isPresented: Binding(get: { model.exportURL != nil }, set: {
            if !$0 {
                model.removeExport()
            }
        }), onDismiss: { model.removeExport() }, content: {
            if let url = model.exportURL {
                PayrollShareView(url: url, copy: copy) { model.removeExport() }
            }
        })
        .accessibilityIdentifier("payroll-run")
    }

    private func header(_ run: PayrollRunDetail) -> some View {
        Section {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                FiveRecordRow(copy.month(run.period), subtitle: copy.people(run.people), leading: .symbol("calendar"))
                FiveStatusBadge(kind: run.status.badge, label: copy.status(run.status))
                    .accessibilityIdentifier("payroll-run-status")
                EmployeeNote(text: copy("amount.net"))
                AmountText(amount: run.totals.net, currency: run.currency, copy: copy.amounts, font: .five.largeTitle)
            }
        }
    }

    private func totals(_ run: PayrollRunDetail) -> some View {
        Section(copy("run.totals")) {
            PayrollAmountRows(amounts: run.totals, currency: run.currency, copy: copy)
        }
    }

    private func history(_ run: PayrollRunDetail) -> some View {
        Section(copy("run.history")) {
            FinanceFact(label: copy("run.created"), value: who(run.createdBy, at: nil))
            FinanceFact(label: copy("run.reviewed"), value: who(run.reviewedBy, at: run.reviewedAt))
            FinanceFact(label: copy("run.approved"), value: who(run.approvedBy, at: run.approvedAt))
            FinanceFact(label: copy("run.paid"), value: run.paidAt.map(copy.instant) ?? copy("who.none"))
        }
    }

    /// The server sends account ids only, which are never shown.
    private func who(_ id: UUID?, at date: Date?) -> String {
        guard let id else { return copy("who.none") }
        let name = copy(id == UUID(uuidString: model.context.scope.userID) ? "who.you" : "who.other")
        return date.map { copy.format("who.at", name, copy.instant($0)) } ?? name
    }
}
