import CoreNetwork
import DesignSystem
import SwiftUI

/// The existing generated per-interview rights decide which changes can be reviewed.
struct ApplicationInterviewDetailPage: View {
    let model: ApplicationInterviewsModel
    let id: UUID
    let language: FiveAppLanguage
    @Environment(\.scenePhase) private var scenePhase
    @State private var displayOwner = UUID()
    @State private var isVisible = false
    @State private var review: ApplicationInterviewDraft?
    @State private var reschedule: ApplicationInterviewTimeDraft?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            if model.hasRetired {
                LiveProblemView(problem: APIProblem(.denied), language: language, retry: model.load)
            } else if let row = model.interview(id) {
                if let intent = model.intent(id) {
                    Section {
                        InterviewIntentNotice(intent: intent, language: language, canRetry: model.canRetry(id)) {
                            await model.retry(id)
                        }
                    }
                }
                facts(row)
                if model.snapshot?.editable == true, !model.isLocked(id) { actions(row) }
            } else if case let .failed(problem) = model.phase {
                LiveProblemView(problem: problem, language: language, retry: model.load)
            } else if model.snapshot != nil {
                HiringNote(copy("interview.gone"))
            } else {
                ProgressView(copy("applicationInterview.loading"))
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("interview.title"))
        .onAppear { isVisible = true }
        .task(id: isVisible && scenePhase != .background) {
            if isVisible, scenePhase != .background {
                await model.activate(owner: displayOwner)
            } else {
                model.deactivate(owner: displayOwner)
            }
        }
        .onDisappear {
            isVisible = false
            model.deactivate(owner: displayOwner)
        }
        .refreshable { await model.load() }
        .confirmationDialog(
            copy("applicationInterview.review"), isPresented: reviewShown,
            titleVisibility: .visible, presenting: review
        ) { draft in
            Button(copy(actionKey(draft.change)), role: draft.change == .cancel ? .destructive : nil) {
                reschedule = nil
                Task { await model.submit(draft) }
            }
            .accessibilityIdentifier("application-interview-confirm")
            Button(copy("action.cancel"), role: .cancel) {}
        } message: { draft in
            Text(confirmation(draft.change))
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .onChange(of: model.interview(id)?.stamp) {
            if model.interview(id)?.stamp != reschedule?.original.stamp { reschedule = nil }
            if model.interview(id)?.stamp != review?.stamp { review = nil }
        }
        .accessibilityIdentifier("application-interview-detail")
    }

    private var reviewShown: Binding<Bool> {
        Binding(get: { review != nil }, set: { if !$0 { review = nil } })
    }

    private func mayOpenMeeting(_ row: HiringInterview, link: URL) -> Bool {
        row.status.isOpen && ApplicationInterviewDraft.isPlaceValid(link.absoluteString)
    }

    private func facts(_ row: HiringInterview) -> some View {
        Section {
            Text(row.title ?? copy.kind(row.kind))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
            HiringFact(copy("interview.role"), row.roleTitle)
            HiringFact(copy("interview.status"), copy.status(row.status))
                .accessibilityIdentifier("application-interview-status")
            HiringFact(copy("interview.kind"), copy.kind(row.kind))
            HiringFact(copy("interview.starts"), copy.when(row.startsAt))
            HiringFact(copy("interview.ends"), row.endsAt.map { copy.when($0) })
            HiringFact(copy("interview.place"), row.locationOrLink)
            if let link = row.meetingLink, mayOpenMeeting(row, link: link) {
                Link(destination: link) {
                    Label(copy("interview.openLink"), systemImage: "video")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("application-interview-meeting")
            }
        }
    }

    @ViewBuilder
    private func actions(_ row: HiringInterview) -> some View {
        let changes: [HiringInterviewChange] = [.completed, .noShow, .cancel]
        let drafts = changes.map { ApplicationInterviewDraft(row, change: $0) }.filter(model.allows)
        let canReschedule = row.canReschedule && row.status.isOpen
        if !drafts.isEmpty || canReschedule {
            Section {
                ForEach(drafts.indices, id: \.self) { index in
                    let draft = drafts[index]
                    Button(copy(actionKey(draft.change)), role: draft.change == .cancel ? .destructive : nil) {
                        review = draft
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("application-interview-\(actionKey(draft.change))")
                }
                if canReschedule {
                    Button(copy("interview.action.reschedule")) {
                        reschedule = ApplicationInterviewTimeDraft(row)
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("application-interview-reschedule")
                }
            }
        }
        if let reschedule, reschedule.id == row.id {
            Section {
                ApplicationInterviewTimeEditor(draft: reschedule, language: language) { draft in
                    guard model.allows(draft) else { return }
                    review = draft
                } cancel: { self.reschedule = nil }
            }
        }
    }

    private func actionKey(_ change: HiringInterviewChange) -> String {
        switch change {
        case .completed: "interview.action.completed"
        case .noShow: "interview.action.noShow"
        case .cancel: "interview.action.cancel"
        case .reschedule: "interview.action.reschedule"
        }
    }

    private func confirmation(_ change: HiringInterviewChange) -> String {
        switch change {
        case .completed: copy("interview.confirm.completed")
        case .noShow: copy("interview.confirm.noShow")
        case .cancel: copy("interview.confirm.cancel")
        case let .reschedule(start, end, place):
            copy.format(
                "applicationInterview.confirmTime", copy.when(start), copy.when(end),
                place.isEmpty ? copy("applicationInterview.noPlace") : place
            )
        }
    }
}
