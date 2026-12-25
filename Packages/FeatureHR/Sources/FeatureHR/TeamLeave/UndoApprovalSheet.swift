import CoreNetwork
import DesignSystem
import SwiftUI

/// Says what withdrawing an approval does, and asks for the note the colleague will read.
struct UndoApprovalSheet: View {
    let model: EmployeeLeaveModel
    let item: PastLeave
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    private var isLocked: Bool {
        model.write.isSending || model.write.unconfirmedDraft != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LeaveRequestSummary(request: item.request, copy: copy)
                    Label(copy.text("undo.warning"), systemImage: "exclamationmark.triangle")
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("undo-approval-warning")
                }
                Section {
                    WorkTextField(
                        label: copy.text("undo.note"), text: $note, identifier: "undo-approval-note",
                        error: note.count > LeaveUndo.noteLimit ? copy.text("request.noteTooLong") : nil,
                        lines: 3 ... 6
                    )
                    .disabled(isLocked)
                }
                sendSection
            }
            .navigationTitle(copy.text("undo.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text("request.close")) { dismiss() }
                        .accessibilityIdentifier("undo-approval-close")
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .onChange(of: note) { model.write.clear() }
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task {
                    await model.load()
                    dismiss()
                }
            }
            if model.write.unconfirmedDraft == nil {
                FiveButton(
                    copy.text(model.write.isSending ? "request.busy" : "undo.button"), role: .destructive,
                    isDisabled: isDisabled
                ) {
                    Task {
                        await model.undo(item.id, note: note)
                        if model.write.isSaved {
                            dismiss()
                        }
                    }
                }
                .accessibilityIdentifier("undo-approval-send")
            }
        }
    }

    private var isDisabled: Bool {
        note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.count > LeaveUndo.noteLimit
            || model.write.isSending || model.write.isSaved
    }
}
