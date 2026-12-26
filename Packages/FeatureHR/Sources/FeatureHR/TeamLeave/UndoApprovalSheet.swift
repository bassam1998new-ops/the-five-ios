import CoreNetwork
import DesignSystem
import SwiftUI

/// Says what withdrawing an approval does, and asks for the note the colleague will read.
struct UndoApprovalSheet<Summary: View>: View {
    let write: SafeWrite<LeaveUndo, UUID>
    let language: FiveAppLanguage
    let send: (String) async -> Void
    /// Run when a repeated send confirms what the first one did.
    let checked: () async -> Void
    @ViewBuilder let summary: Summary
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss

    private var copy: LeaveCopy {
        LeaveCopy(language: language)
    }

    private var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    summary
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
        .environment(\.layoutDirection, language.layoutDirection)
        .onChange(of: note) { write.clear() }
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(write, language: language) { _ in
                Task {
                    await checked()
                    dismiss()
                }
            }
            if write.unconfirmedDraft == nil {
                FiveButton(
                    copy.text(write.isSending ? "request.busy" : "undo.button"), role: .destructive,
                    isDisabled: isDisabled
                ) {
                    Task {
                        await send(note)
                        if write.isSaved {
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
            || write.isSending || write.isSaved
    }
}
