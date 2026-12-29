import CoreNetwork
import DesignSystem
import SwiftUI

struct PayrollRunsListPage: View {
    @State private var model: PayrollRunsModel
    @State private var selected: UUID?
    @State private var creating = false

    init(context: HRFeatureContext, fixed: PayrollStatus? = nil) {
        _model = State(initialValue: PayrollRunsModel(context: context, fixed: fixed))
    }

    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if model.fixed == nil {
                controls
            }
            results
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .modifier(PayrollPrivacyToolbar(copy: copy))
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: model.filter) { _, _ in Task { await model.load(fresh: true) } }
        .navigationDestination(item: $selected) { id in
            PayrollRunView(context: model.context, id: id)
        }
        .sheet(isPresented: $creating) {
            PayrollCreateView(model: model) { opened in
                creating = false
                selected = opened
            }
        }
        .accessibilityIdentifier(model.fixed == nil ? "payroll-runs" : "payroll-history")
    }

    private var controls: some View {
        Section {
            FiveButton(copy("runs.new"), systemName: "plus") {
                model.write.clear()
                creating = true
            }
            .accessibilityIdentifier("payroll-new-run")
            BoardMenuFilter(
                title: copy("runs.filter"), selection: $model.filter,
                options: [nil] + PayrollStatus.allCases.filter { $0 != .cancelled }.map(Optional.some),
                name: { $0.map(copy.status) ?? copy("runs.all") }, showsTitle: true
            )
            .accessibilityIdentifier("payroll-run-filter")
        }
    }

    private var results: some View {
        Section {
            if model.runs.value == nil || model.runs.problem != nil {
                LiveStateView(model.runs, language: copy.language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
            if let page = model.runs.value {
                if page.items.isEmpty {
                    let filtered = model.fixed != nil || model.filter != nil
                    EmployeeNote(text: copy(filtered ? "runs.emptyFiltered" : "runs.empty"))
                        .accessibilityIdentifier("payroll-runs-empty")
                }
                ForEach(page.items) { run in
                    PayrollRunRow(run: run, copy: copy) { selected = run.id }
                }
                if let problem = model.moreProblem {
                    EmployeeNote(text: problem.message ?? LiveCopy.title(problem, language: copy.language))
                    Button(LiveCopy.retry(copy.language)) { Task { await model.load(fresh: true) } }
                } else if page.hasMore {
                    Button(copy("runs.more")) { Task { await model.loadMore() } }
                        .disabled(model.isLoadingMore)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("payroll-runs-more")
                }
                if model.fixed == nil {
                    EmployeeNote(text: copy("runs.archivedNote"))
                }
            }
        }
    }
}

struct PayrollCreateView: View {
    @Bindable var model: PayrollRunsModel
    /// Closes the sheet, opening the given run when there is one.
    let done: (UUID?) -> Void

    private var copy: PayrollCopy {
        PayrollCopy(language: model.context.language)
    }

    private var locked: Bool {
        model.write.isSending || model.write.unconfirmedDraft != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if case let .confirmed(receipt) = model.write.phase {
                    receiptSection(receipt)
                } else if model.write.isSaved {
                    savedSection
                } else {
                    formSection
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("runs.new"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("close")) { close(nil) }
                        .accessibilityIdentifier("payroll-create-close")
                }
            }
            .task { await model.loadCurrency() }
        }
    }

    private func reloadCurrency() async {
        await model.loadCurrency()
    }

    private var formSection: some View {
        Section {
            Picker(copy("create.month"), selection: $model.period) {
                ForEach(model.months, id: \.self) { month in
                    Text(copy.month(month)).tag(month)
                }
            }
            .disabled(locked)
            .accessibilityIdentifier("payroll-create-month")
            if let currency = model.currency.value {
                FinanceFact(label: copy("create.currency"), value: currency)
            } else {
                LiveStateView(model.currency, language: copy.language, retry: reloadCurrency, content: { _ in
                    EmptyView()
                })
            }
            EmployeeNote(text: copy("create.body"))
            if model.monthAlreadyExists {
                EmployeeNote(text: copy("create.exists"))
                    .accessibilityIdentifier("payroll-create-exists")
            }
            Button(copy("create.action")) { Task { await model.create() } }
                .disabled(locked || model.currency.value == nil)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("payroll-create-send")
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await model.load() }
            }
        }
    }

    private func receiptSection(_ receipt: PayrollRunReceipt) -> some View {
        Section {
            Text(copy.format("create.done", copy.month(receipt.period)))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("payroll-create-done")
            Button(copy("create.open")) { close(receipt.id) }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("payroll-create-open")
        }
    }

    /// The server confirmed the run but no longer says which one it was. The list behind shows it.
    private var savedSection: some View {
        Section {
            Text(LiveCopy.text("live.savedEarlier", copy.language))
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("payroll-create-done")
        }
    }

    private func close(_ open: UUID?) {
        model.write.clear()
        done(open)
    }
}
