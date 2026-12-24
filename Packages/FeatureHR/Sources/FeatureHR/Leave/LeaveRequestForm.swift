import CoreNetwork
import DesignSystem
import SwiftUI

struct LeaveRequestForm: View {
    let model: LeaveModel
    let onOpen: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false
    @State private var quoteAttempt = 0

    private var form: LeaveFormModel {
        model.form
    }

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let receipt = form.receipt {
                    LeaveReceiptView(receipt: receipt, copy: copy, open: open, done: close)
                } else {
                    draft
                }
            }
            .navigationTitle(copy.text("request.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text("request.close"), action: close)
                        .accessibilityIdentifier("leave-request-close")
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .task { await model.loadTypes() }
        // A swipe closes the sheet too; a seen receipt must not come back.
        .onDisappear { form.reset() }
    }

    private var draft: some View {
        Form {
            Section {
                typeRow
                datePickers
            }
            .disabled(form.isLocked)
            Section(copy.text("request.workdays")) {
                LeaveQuoteRows(form: form, copy: copy) { quoteAttempt += 1 }
            }
            noteSection
            sendSection
        }
        .task(id: "\(form.start.key) \(form.end.key) \(quoteAttempt)") { await form.loadQuote() }
        .task(id: form.start.year) { await form.loadBalances() }
        .onChange(of: model.types.value, initial: true) { _, types in
            form.chooseDefaultType(types ?? [])
        }
        .onChange(of: LeaveDraftStamp(form)) { _, _ in form.clearRefusal() }
    }

    @ViewBuilder
    private var typeRow: some View {
        if model.types.value?.isEmpty == true {
            EmployeeNote(text: copy.text("types.none"))
        } else if model.types.value == nil, let problem = model.types.problem {
            LiveProblemView(problem: problem, language: model.context.language) { await model.loadTypes() }
        } else {
            typePicker
        }
    }

    private var typePicker: some View {
        @Bindable var form = model.form
        return VStack(alignment: .leading) {
            Picker(copy.text("request.type"), selection: $form.typeID) {
                ForEach(model.types.value ?? []) { type in
                    Text(typeLabel(type)).tag(UUID?.some(type.id))
                }
            }
            .accessibilityIdentifier("leave-type")
            fieldError("leaveTypeId")
        }
    }

    private func typeLabel(_ type: LeaveType) -> String {
        guard let value = form.balances.value, let balance = value.items.first(where: { $0.typeID == type.id })
        else { return type.name }
        return copy.text("request.typeLeft", type.name, copy.days(balance.remaining))
    }

    private var datePickers: some View {
        Group {
            DatePicker(
                copy.text("request.from"), selection: day(\.start), in: form.startRange, displayedComponents: .date
            )
            .accessibilityIdentifier("leave-from")
            fieldError("startDate")
            DatePicker(
                copy.text("request.to"), selection: day(\.end), in: form.start.date..., displayedComponents: .date
            )
            .accessibilityIdentifier("leave-to")
            fieldError("endDate")
        }
        .environment(\.calendar, LeaveDay.calendar)
        .environment(\.timeZone, .gmt)
        .environment(\.locale, FiveLocale.westernDigits(for: model.context.language.locale))
    }

    private func day(_ path: ReferenceWritableKeyPath<LeaveFormModel, LeaveDay>) -> Binding<Date> {
        let form = form
        return Binding(get: { form[keyPath: path].date }, set: { form[keyPath: path] = LeaveDay($0) })
    }

    private var noteSection: some View {
        @Bindable var form = model.form
        return Section {
            TextField(copy.text("request.note"), text: $form.reason, axis: .vertical)
                .lineLimit(3...)
                .disabled(form.isLocked)
                .accessibilityIdentifier("leave-note")
            if form.reason.count > LeaveFormModel.reasonLimit {
                warning(copy.text("request.noteTooLong"))
            }
            fieldError("reason")
        } footer: {
            Text(copy.text("request.footer"))
        }
    }

    private var sendSection: some View {
        Section {
            if form.scheduleChanged {
                warning(copy.text("request.scheduleChanged"))
                    .accessibilityIdentifier("leave-schedule-changed")
            }
            LiveWriteNotice(form.write, language: model.context.language) { _ in
                Task { await model.refresh() }
            }
            if case let .refused(problem) = form.write.phase, problem.kind == .keyReused {
                Button(copy.text("request.openExisting")) {
                    form.clearRefusal()
                    Task { await model.refresh() }
                    dismiss()
                }
                .accessibilityIdentifier("leave-open-existing")
            }
            if form.write.unconfirmedDraft == nil {
                sendButton
            }
        }
    }

    private var sendButton: some View {
        FiveButton(
            copy.text(form.write.isSending ? "request.busy" : "request.send"),
            isDisabled: form.submission == nil || form.write.isSending
        ) {
            isConfirming = true
        }
        .accessibilityIdentifier("leave-send")
        .confirmationDialog(copy.text("request.confirm.title"), isPresented: $isConfirming, titleVisibility: .visible) {
            Button(copy.text("request.send")) {
                Task {
                    await form.send()
                    if form.receipt != nil {
                        await model.refresh()
                    }
                }
            }
            Button(copy.text("request.confirm.back"), role: .cancel) {}
        } message: {
            Text(confirmSummary)
        }
    }

    private var confirmSummary: String {
        let type = model.types.value?.first { $0.id == form.typeID }?.name ?? ""
        let days = form.workdays.map { copy.days(Decimal($0.workdays)) } ?? ""
        return "\(type) · \(copy.range(form.start.key, form.end.key)) · \(days)"
    }

    @ViewBuilder
    private func fieldError(_ field: String) -> some View {
        if let message = form.write.problem?.fields[field] {
            warning(message)
        }
    }

    private func warning(_ message: String) -> some View {
        Text(message)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func open(_ id: UUID) {
        close()
        onOpen(id)
    }

    private func close() {
        form.reset()
        dismiss()
    }
}

/// Changing anything the person typed clears an earlier refusal.
private struct LeaveDraftStamp: Equatable {
    let type: UUID?
    let start: LeaveDay
    let end: LeaveDay
    let reason: String

    @MainActor
    init(_ form: LeaveFormModel) {
        type = form.typeID
        start = form.start
        end = form.end
        reason = form.reason
    }
}
