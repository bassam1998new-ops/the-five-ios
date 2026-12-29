import CoreNetwork
import DesignSystem
import SwiftUI

/// What the last move did, and moves whose answer never arrived.
struct StageMoveNotices: View {
    let model: CandidatesModel
    let language: FiveAppLanguage

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        if let notice = model.notice {
            Section {
                switch notice {
                case let .moved(name, from, to):
                    Label(
                        copy.format("move.done", name, copy.stage(from), copy.stage(to)),
                        systemImage: "checkmark.circle"
                    )
                    .accessibilityIdentifier("move-done")
                case let .stale(name, now):
                    Label(copy.format("move.stale", name, copy.stage(now)), systemImage: "arrow.clockwise")
                        .accessibilityIdentifier("move-stale")
                case let .already(name, stage):
                    Label(copy.format("move.already", name, copy.stage(stage)), systemImage: "info.circle")
                        .accessibilityIdentifier("move-already")
                case let .gone(message):
                    Label(message ?? copy("move.gone"), systemImage: "info.circle")
                        .accessibilityIdentifier("move-gone")
                case let .found(name, stage):
                    Label(copy.format("move.found", name, copy.stage(stage)), systemImage: "checkmark.circle")
                        .accessibilityIdentifier("move-found")
                case let .notFound(name, stage):
                    Label(copy.format("move.notFound", name, copy.stage(stage)), systemImage: "exclamationmark.circle")
                        .accessibilityIdentifier("move-not-found")
                case let .notSent(message):
                    Label(message ?? copy("move.notSent"), systemImage: "exclamationmark.circle")
                        .accessibilityIdentifier("move-not-sent")
                }
            }
        }
        if !model.uncheckedMoves.isEmpty {
            Section(copy("move.unconfirmed")) {
                ForEach(model.uncheckedMoves, id: \.applicationID) { move in
                    VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                        HiringRowText(title: model.candidate(move.candidateID)?.name ?? "", lines: [
                            copy.format("move.path", copy.stage(move.from), copy.stage(move.to)),
                            copy("recheck.failed"),
                        ])
                        Button(copy("recheck.action")) {
                            Task { await model.check(move.applicationID) }
                        }
                        .buttonStyle(.borderless)
                        .disabled(model.checking.contains(move.applicationID))
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("move-check")
                    }
                }
            }
        }
    }
}

/// Which application is being moved.
struct StageMoveTarget: Identifiable {
    let candidate: HiringCandidate
    let application: HiringApplication
    var id: UUID {
        application.id
    }
}

struct StageMoveSheet: View {
    let model: CandidatesModel
    let target: StageMoveTarget
    let language: FiveAppLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var stage: HiringStage?
    @State private var reason = ""
    @State private var notifyCandidate = false
    @State private var confirming = false

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private var from: HiringStage {
        target.application.stage
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HiringFact(copy("move.candidate"), target.candidate.name)
                    HiringFact(copy("move.from"), copy.stage(from))
                    Picker(copy("move.to"), selection: $stage) {
                        Text(copy("move.choose")).tag(HiringStage?.none)
                        ForEach(HiringStage.known.filter { $0 != from }, id: \.self) { stage in
                            Text(copy.stage(stage)).tag(HiringStage?.some(stage))
                        }
                    }
                    .accessibilityIdentifier("move-stage-picker")
                }
                Section {
                    TextField(copy("move.reason"), text: $reason, axis: .vertical)
                        .accessibilityLabel(copy("move.reason"))
                        .accessibilityIdentifier("move-reason")
                    HiringFieldError(text: reason.utf16.count > 500 ? copy("form.error.tooLong") : nil)
                }
                Section {
                    if mayNotify {
                        Toggle(copy("move.email"), isOn: $notifyCandidate)
                            .accessibilityIdentifier("move-notify")
                        HiringFact(copy("candidate.email"), target.candidate.email)
                    }
                    HiringNote(copy("move.emailResult"))
                }
                Section {
                    FiveButton(copy("move.action"), isDisabled: stage == nil || reason.utf16.count > 500) {
                        confirming = true
                    }
                    .accessibilityIdentifier("move-submit")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("move.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.cancel")) { dismiss() }
                }
            }
            .confirmationDialog(question, isPresented: $confirming, titleVisibility: .visible) {
                Button(copy("move.action")) { send() }
                Button(copy("action.cancel"), role: .cancel) {}
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
    }

    private var question: String {
        guard let stage else { return "" }
        let confirmation = copy.format("move.confirm", target.candidate.name, copy.stage(from), copy.stage(stage))
        return confirmation + "\n" + copy(mayNotify && notifyCandidate ? "move.emailOn" : "move.emailOff")
    }

    private var mayNotify: Bool {
        model.admission.stageMoves.contains(target.application.id)
            && model.admission.stageEmails.contains(target.application.id)
            && target.candidate.email.flatMap(ContactLink.mail) != nil
    }

    private func send() {
        guard let stage else { return }
        let text = HiringInput.clean(reason)
        let move = HiringStageMove(
            candidateID: target.candidate.id, applicationID: target.application.id, from: from, to: stage,
            reason: text.isEmpty ? nil : text, notifyCandidate: mayNotify && notifyCandidate,
            expectedEmail: mayNotify && notifyCandidate ? target.candidate.email : nil
        )
        dismiss()
        Task { await model.move(move) }
    }
}

struct CandidateRow: View {
    let candidate: HiringCandidate
    let copy: HiringCopy

    var body: some View {
        FiveRecordRow(
            candidate.name, subtitle: candidate.title,
            detail: [candidate.company, candidate.city].compactMap(\.self).joined(separator: " · ").nilIfEmpty,
            leading: BoardRecordPresentation.leading(candidate.name), showsChevron: true
        ) {
            if candidate.isWarm {
                FiveStatusBadge(accent: copy("candidate.warm"))
            }
        }
    }
}

/// The way into interviews, shown only when the server let this person read them.
struct InterviewsLink: View {
    let model: CandidatesModel
    let copy: HiringCopy
    let open: () -> Void

    var body: some View {
        if model.interviews.list.value != nil {
            Button(action: open) {
                Label(copy("interviews.title"), systemImage: "calendar")
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            }
            .accessibilityIdentifier("hiring-interviews-link")
        }
    }
}

extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
