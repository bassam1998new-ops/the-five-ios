import CoreNetwork
import DesignSystem
import SwiftUI

/// HR writes down leave for a colleague. It waits for approval like any request.
struct RecordLeaveSheet: View {
    @State private var model: RecordLeaveModel
    @State private var isConfirming = false
    @State private var reviewed: RecordLeaveModel.Review?
    @State private var quoteAttempt = 0
    @Environment(\.dismiss) private var dismiss
    private let onSaved: () async -> Void

    init(context: HRFeatureContext, onSaved: @escaping () async -> Void) {
        _model = State(initialValue: RecordLeaveModel(context: context))
        self.onSaved = onSaved
    }

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    private var problems: [String: String] {
        model.write.problem?.fields ?? [:]
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.write.isSaved {
                    RecordedLeaveReceipt(receipt: model.receipt, name: model.personName, copy: copy) { dismiss() }
                } else {
                    form
                }
            }
            .navigationTitle(copy.text("record.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text("request.close")) { dismiss() }
                        .accessibilityIdentifier("record-leave-close")
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .task { await model.load() }
    }

    private var form: some View {
        Form {
            Section {
                person
            }
            .disabled(model.isLocked)
            if model.draft.employeeID != nil {
                leave
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.five.canvas)
        .task(id: "\(stamp) \(quoteAttempt)") {
            if model.draft.employeeID != nil {
                await model.draft.loadQuote()
            }
        }
        .task(id: "\(model.draft.employeeID?.uuidString ?? "") \(model.draft.start.year)") {
            if model.draft.employeeID != nil {
                await model.draft.loadBalances()
            }
        }
        .onChange(of: "\(stamp) \(model.draft.typeID?.uuidString ?? "") \(model.draft.reason)") {
            model.clearRefusal()
        }
    }

    private var stamp: String {
        "\(model.draft.employeeID?.uuidString ?? "") \(model.draft.start.key) \(model.draft.end.key)"
    }

    @ViewBuilder
    private var person: some View {
        @Bindable var draft = model.draft
        if model.people.value != nil {
            if model.people.value?.recordable.isEmpty == true {
                EmployeeNote(text: copy.text("record.noPeople"))
            } else {
                Picker(copy.text("record.person"), selection: $draft.employeeID) {
                    Text(copy.text("record.choosePerson")).tag(UUID?.none)
                    ForEach(model.people.value?.recordable ?? []) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                .accessibilityIdentifier("record-leave-person")
            }
        } else {
            LiveStateView(model.people, language: copy.language, retry: { await model.load() }, content: { _ in
                EmptyView()
            })
        }
    }

    @ViewBuilder
    private var leave: some View {
        Section {
            LeaveTypeRow(draft: model.draft, types: model.types, problems: problems) { await model.load() }
            LeaveDateFields(draft: model.draft, problems: problems)
        }
        .disabled(model.isLocked)
        Section(copy.text("request.workdays")) {
            LeaveQuoteRows(form: model.draft, copy: copy, overKey: "record.over") { quoteAttempt += 1 }
            if let problem = model.balanceProblem {
                LiveProblemView(problem: problem, language: copy.language) { await model.draft.loadBalances() }
            } else if !model.draft.hasCurrentBalances {
                ProgressView().accessibilityLabel(copy.text("quote.counting"))
            }
        }
        Section {
            LeaveNoteField(draft: model.draft, problems: problems, isLocked: model.isLocked)
            if model.isOverBalance {
                TextField(copy.text("record.overNote"), text: $model.overrideNote, axis: .vertical)
                    .lineLimit(2...)
                    .disabled(model.isLocked)
                    .accessibilityIdentifier("record-leave-override")
            }
        } footer: {
            Text(copy.text("record.footer"))
        }
        sendSection
    }

    private var sendSection: some View {
        Section {
            if model.scheduleChanged {
                LeaveWarning(message: copy.text("request.scheduleChanged"))
            }
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await onSaved() }
            }
            if model.write.unconfirmedDraft == nil {
                sendButton
            }
        }
    }

    private var sendButton: some View {
        FiveButton(
            copy.text(model.write.isSending ? "request.busy" : "record.send"),
            isDisabled: model.review == nil || model.write.isSending
        ) {
            guard let review = model.review else { return }
            reviewed = review
            isConfirming = true
        }
        .accessibilityIdentifier("record-leave-send")
        .confirmationDialog(copy.text("record.confirm.title"), isPresented: $isConfirming, titleVisibility: .visible) {
            Button(copy.text("record.send")) {
                guard let review = reviewed else { return }
                reviewed = nil
                Task {
                    await model.send(reviewed: review)
                    if model.write.isSaved {
                        await onSaved()
                    }
                }
            }
            Button(copy.text("request.confirm.back"), role: .cancel) { reviewed = nil }
        } message: {
            Text(summary)
        }
    }

    private var summary: String {
        guard let reviewed else { return "" }
        let leave = reviewed.record.leave
        let days = copy.days(Decimal(leave.workdays))
        return "\(reviewed.name) · \(copy.range(leave.startDate, leave.endDate)) · \(days)"
    }
}
