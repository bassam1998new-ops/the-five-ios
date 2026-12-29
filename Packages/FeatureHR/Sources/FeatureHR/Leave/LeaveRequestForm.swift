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
                if form.isSent {
                    LeaveReceiptView(receipt: form.receipt, copy: copy, open: open, done: close)
                } else {
                    draft
                }
            }
            .navigationTitle(copy.text("request.title"))
            .accountInlineTitle()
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

    private var problems: [String: String] {
        form.write.problem?.fields ?? [:]
    }

    private var draft: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                EmployeeBoardCard {
                    LeaveTypeRow(draft: form, types: model.types, problems: problems) { await model.loadTypes() }
                        .pickerStyle(.menu)
                    Divider()
                    LeaveDateFields(draft: form, problems: problems, ownLayout: true)
                }
                .disabled(form.isLocked)
                EmployeeBoardCard(
                    title: copy.text("request.workdays"), symbol: "calendar", accent: Color.five.primaryAction
                ) {
                    LeaveQuoteRows(form: form, copy: copy, prominent: true) { quoteAttempt += 1 }
                }
                EmployeeBoardCard {
                    LeaveNoteField(draft: form, problems: problems, isLocked: form.isLocked)
                }
                EmployeeNote(text: copy.text("request.footer"))
                sendNotices
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if form.write.unconfirmedDraft == nil {
                VStack(spacing: 0) {
                    Divider()
                    sendButton
                        .padding(.horizontal, CGFloat.five.screenMargin)
                        .padding(.vertical, CGFloat.five.space12)
                }
                .background(Color.five.surface)
            }
        }
        .task(id: "\(form.start.key) \(form.end.key) \(quoteAttempt)") { await form.loadQuote() }
        .task(id: form.start.year) { await form.loadBalances() }
        .onChange(of: model.types.value, initial: true) { _, types in
            form.chooseDefaultType(types ?? [])
        }
        .onChange(of: LeaveDraftStamp(form)) { _, _ in form.clearRefusal() }
    }

    @ViewBuilder
    private var sendNotices: some View {
        if form.scheduleChanged {
            LeaveWarning(message: copy.text("request.scheduleChanged"))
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
    }

    private var sendButton: some View {
        FiveButton(
            copy.text(form.write.isSending ? "request.busy" : "request.send"),
            isDisabled: form.submission == nil || form.write.isSending, systemName: "arrow.forward"
        ) {
            isConfirming = true
        }
        .accessibilityIdentifier("leave-send")
        .confirmationDialog(copy.text("request.confirm.title"), isPresented: $isConfirming, titleVisibility: .visible) {
            Button(copy.text("request.send")) {
                Task {
                    await form.send()
                    if form.isSent {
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
