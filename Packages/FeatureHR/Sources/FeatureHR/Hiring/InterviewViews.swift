import CoreNetwork
import DesignSystem
import SwiftUI

struct InterviewsView: View {
    @Bindable var model: InterviewsModel
    let language: FiveAppLanguage
    @State private var selected: UUID?
    @State private var form: InterviewFormModel?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            InterviewNotice(model: model, language: language)
            if model.list.value == nil || model.list.problem != nil {
                LiveStateView(model.list, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            }
            if model.list.value != nil {
                Section {
                    Button(copy("interview.schedule")) {
                        form = model.form(for: .init())
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("interview-new")
                    Picker(copy("interviews.title"), selection: $model.showsPast) {
                        Text(copy("interviews.upcoming")).tag(false)
                        Text(copy("interviews.past")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("interview-period")
                }
                rows
            }
        }
        .navigationTitle(copy("interviews.title"))
        .task { await model.reload() }
        .refreshable { await model.reload() }
        .navigationDestination(item: $selected) { id in
            InterviewDetailView(model: model, id: id, language: language)
        }
        .sheet(isPresented: Binding(get: { form != nil }, set: {
            if !$0 {
                form = nil
            }
        })) {
            if let form {
                InterviewFormView(form: form, language: language) { self.form = nil }
            }
        }
        .accessibilityIdentifier("hiring-interviews")
    }

    private var rows: some View {
        let interviews = model.showsPast ? model.past() : model.upcoming()
        return Section {
            if interviews.isEmpty {
                HiringNote(copy(model.showsPast ? "interviews.nonePast" : "interviews.empty"))
                    .accessibilityIdentifier("interviews-empty")
            }
            ForEach(interviews) { interview in
                Button {
                    selected = interview.id
                } label: {
                    HiringRowText(title: interview.candidateName ?? interview.title ?? copy("interview.title"), lines: [
                        copy.when(interview.startsAt),
                        [copy.kind(interview.kind), copy.status(interview.status)].joined(separator: " · "),
                        interview.roleTitle,
                    ])
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("interview-row")
            }
            HiringMore(pages: model.pages, language: language) { await model.loadMore() }
        }
    }
}

struct InterviewNotice: View {
    let model: InterviewsModel
    let language: FiveAppLanguage

    var body: some View {
        if let notice = model.notice {
            Section {
                switch notice {
                case .saved:
                    Label(HiringCopy(language: language)("interview.saved"), systemImage: "checkmark.circle")
                        .accessibilityIdentifier("interview-saved")
                case let .changedElsewhere(message):
                    Label(message ?? HiringCopy(language: language)("interview.changed"), systemImage: "info.circle")
                        .accessibilityIdentifier("interview-changed")
                }
            }
        }
    }
}

struct InterviewDetailView: View {
    let model: InterviewsModel
    let id: UUID
    let language: FiveAppLanguage
    @State private var confirming: HiringInterviewChange?
    @State private var form: InterviewFormModel?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            InterviewNotice(model: model, language: language)
            if let interview = model.interview(id) {
                facts(interview)
                actions(interview)
            } else {
                HiringNote(copy("interview.gone"))
            }
        }
        .navigationTitle(copy("interview.title"))
        .refreshable { await model.reload() }
        .confirmationDialog(
            confirming.map { copy("interview.confirm.\(name($0))") } ?? "",
            isPresented: Binding(get: { confirming != nil }, set: {
                if !$0 {
                    confirming = nil
                }
            }),
            titleVisibility: .visible
        ) {
            if let change = confirming {
                Button(copy("interview.action.\(name(change))"), role: change == .cancel ? .destructive : nil) {
                    Task { await model.change(id, change) }
                }
            }
            Button(copy("action.back"), role: .cancel) {}
        }
        .sheet(isPresented: Binding(get: { form != nil }, set: {
            if !$0 {
                form = nil
            }
        })) {
            if let form {
                InterviewFormView(form: form, language: language) { self.form = nil }
            }
        }
    }

    private func name(_ change: HiringInterviewChange) -> String {
        switch change {
        case .reschedule: "reschedule"
        case .cancel: "cancel"
        case .completed: "completed"
        case .noShow: "noShow"
        }
    }

    private func facts(_ interview: HiringInterview) -> some View {
        Section {
            HiringFact(copy("interview.candidate"), interview.candidateName)
            HiringFact(copy("candidate.email"), interview.candidateEmail.map(FiveLocalization.isolateLTR))
            HiringFact(copy("interview.titleField"), interview.title)
            HiringFact(copy("interview.role"), interview.roleTitle)
            HiringFact(copy("interview.kind"), copy.kind(interview.kind))
            HiringFact(copy("interview.status"), copy.status(interview.status))
            HiringFact(copy("interview.starts"), copy.when(interview.startsAt))
            HiringFact(copy("interview.ends"), interview.endsAt.map { copy.when($0) })
            HiringFact(copy("interview.place"), interview.locationOrLink)
            if let link = interview.meetingLink, interview.status != .cancelled {
                Link(destination: link) {
                    Label(copy("interview.openLink"), systemImage: "video")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("interview-open-link")
            }
        }
    }

    @ViewBuilder
    private func actions(_ interview: HiringInterview) -> some View {
        let write = model.writes[id]
        if interview.canReschedule || interview.canRecordOutcome || interview.canCancel || write != nil {
            Section {
                if let write {
                    RepeatableWriteNotice(write: write, language: language)
                }
                if write?.isSending == true {
                    ProgressView(copy("action.saving"))
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                } else if write?.isLocked != true {
                    if interview.canReschedule {
                        FiveButton(copy("interview.action.reschedule"), role: .secondary) {
                            form = model.form(rescheduling: interview)
                        }
                        .accessibilityIdentifier("interview-reschedule")
                    }
                    // An outcome is recorded once the interview has begun.
                    if interview.canRecordOutcome, interview.startsAt.map({ $0 <= Date() }) == true {
                        FiveButton(copy("interview.action.completed")) { confirming = .completed }
                            .accessibilityIdentifier("interview-completed")
                        FiveButton(copy("interview.action.noShow"), role: .secondary) { confirming = .noShow }
                            .accessibilityIdentifier("interview-no-show")
                    }
                    if interview.canCancel {
                        FiveButton(copy("interview.action.cancel"), role: .destructive) { confirming = .cancel }
                            .accessibilityIdentifier("interview-cancel")
                    }
                }
            }
        }
    }
}
