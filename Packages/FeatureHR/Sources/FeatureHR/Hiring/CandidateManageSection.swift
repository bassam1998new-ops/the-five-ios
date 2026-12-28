import CoreNetwork
import DesignSystem
import SwiftUI

/// Editing, archiving and restoring, each only when the server says this person may.
struct CandidateManageSection: View {
    let model: CandidateRecordModel
    let candidate: HiringCandidate
    let rights: HiringCandidateRights
    let language: FiveAppLanguage
    let edit: () -> Void
    @State private var asks = false

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        if rights.canEdit || rights.canArchive || model.archive.problem != nil {
            Section {
                if rights.canEdit {
                    Button(copy("edit.action"), action: edit)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("candidate-edit")
                }
                LiveWriteNotice(model.archive, language: language) { _ in
                    Task { await model.reload() }
                }
                if model.archive.isSending {
                    ProgressView(copy("action.saving"))
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                } else if rights.canArchive, model.archive.unconfirmedDraft == nil {
                    archiveButton
                }
            }
        }
    }

    private var archiveButton: some View {
        let action = copy(candidate.isArchived ? "archive.restore" : "archive.action")
        return Button(action, role: candidate.isArchived ? nil : .destructive) { asks = true }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier(candidate.isArchived ? "candidate-restore" : "candidate-archive")
            .confirmationDialog(
                copy.format(candidate.isArchived ? "archive.restoreConfirm" : "archive.confirm", candidate.name),
                isPresented: $asks, titleVisibility: .visible
            ) {
                Button(action) {
                    Task { await model.setArchived(!candidate.isArchived) }
                }
                Button(copy("action.cancel"), role: .cancel) {}
            }
    }
}
