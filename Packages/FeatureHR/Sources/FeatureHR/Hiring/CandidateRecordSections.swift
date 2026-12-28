import CoreNetwork
import DesignSystem
import SwiftUI

/// Puts the candidate on another open role.
struct AddToRoleSection: View {
    let model: CandidateRecordModel
    let language: FiveAppLanguage
    @State private var chosen: HiringRole?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        let roles = model.openRoles
        if !roles.isEmpty || model.addition.problem != nil {
            Section {
                LiveWriteNotice(model.addition, language: language) { _ in
                    Task { await model.load() }
                }
                if model.addition.isSending {
                    ProgressView(copy("action.saving"))
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                } else if model.addition.unconfirmedDraft == nil {
                    ForEach(roles) { role in
                        Button(copy.format("add.role", role.title)) { chosen = role }
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .accessibilityIdentifier("candidate-add-role")
                            .confirmationDialog(
                                copy.format("add.confirm", role.title), isPresented: isAsking(about: role),
                                titleVisibility: .visible
                            ) {
                                Button(copy("add.title")) {
                                    Task { await model.add(to: role.id) }
                                }
                                Button(copy("action.cancel"), role: .cancel) {}
                            }
                    }
                }
            } header: {
                Text(copy("add.title"))
            }
        }
    }

    private func isAsking(about role: HiringRole) -> Binding<Bool> {
        Binding(get: { chosen?.id == role.id }, set: { if !$0 { chosen = nil } })
    }
}

/// What the team wrote, and a field to write more.
struct CandidateNotesSection: View {
    @Bindable var model: CandidateRecordModel
    let language: FiveAppLanguage

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private var isLocked: Bool {
        model.note.isSending || model.note.unconfirmedDraft != nil
    }

    var body: some View {
        Section(copy("notes.title")) {
            if let notes = model.notes.value {
                if notes.isEmpty {
                    HiringNote(copy("notes.empty"))
                }
                ForEach(notes) { row($0) }
            }
            if model.notes.value == nil || model.notes.problem != nil {
                LiveStateView(model.notes, language: language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
        }
        if model.notes.value != nil {
            composer
        }
    }

    private func row(_ note: CandidateNote) -> some View {
        HiringRowText(title: note.text, lines: [
            copy.date(note.createdAt, time: true),
            note.isMine ? copy("notes.mine") : nil,
            note.audience == .onlyMe ? copy("notes.onlyMe") : nil,
        ])
        .accessibilityIdentifier("candidate-note")
    }

    private var composer: some View {
        Section(copy("notes.add")) {
            WorkTextField(
                label: copy("notes.field"), text: $model.text, identifier: "candidate-note-text",
                error: model.text.utf16.count > CandidateNoteDraft.limit ? copy("notes.tooLong") : nil,
                lines: 3 ... 8
            )
            .disabled(isLocked)
            Picker(copy("notes.audience"), selection: $model.audience) {
                Text(copy("notes.team")).tag(CandidateNote.Audience.team)
                Text(copy("notes.onlyMe")).tag(CandidateNote.Audience.onlyMe)
            }
            .disabled(isLocked)
            .accessibilityIdentifier("candidate-note-audience")
            LiveWriteNotice(model.note, language: language) { _ in
                Task { await model.load() }
            }
            if model.note.unconfirmedDraft == nil {
                FiveButton(
                    copy(model.note.isSending ? "action.saving" : "notes.send"),
                    isDisabled: model.draft == nil || model.note.isSending
                ) {
                    Task { await model.sendNote() }
                }
                .accessibilityIdentifier("candidate-note-send")
            }
        }
        .onChange(of: model.text) { model.note.clear() }
    }
}
