import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct CandidateDetailView: View {
    let model: CandidatesModel
    let id: UUID
    let language: FiveAppLanguage
    @State private var moving: StageMoveTarget?
    @State private var scheduling: InterviewFormModel?
    @State private var record: CandidateRecordModel
    @State private var editing: CandidateEditModel?
    @State private var cv: CandidateCVModel

    init(model: CandidatesModel, id: UUID, language: FiveAppLanguage) {
        self.model = model
        self.id = id
        self.language = language
        _record = State(initialValue: CandidateRecordModel(candidates: model, candidate: id))
        _cv = State(initialValue: model.cvModel(for: id))
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private var detail: HiringCandidateDetail? {
        model.detail.value.flatMap { $0.candidate.id == id ? $0 : nil }
    }

    var body: some View {
        List {
            StageMoveNotices(model: model, language: language)
            InterviewNotice(model: model.interviews, language: language)
            if detail == nil || model.detail.problem != nil {
                LiveStateView(model.detail, language: language, retry: {
                    await model.open(id)
                    await cv.activateIfNeeded()
                }, content: { _ in
                    EmptyView()
                })
            }
            if let detail {
                about(detail.candidate)
                CandidateManageSection(
                    model: record, candidate: detail.candidate, rights: detail.rights, language: language
                ) {
                    editing = CandidateEditModel(
                        candidates: model, candidate: detail.candidate, canEditPay: detail.rights.canEditPay
                    )
                }
                contact(detail.candidate)
                CandidateCVSection(model: cv, language: language)
                pay(detail.candidate)
                applications(detail)
                if !detail.candidate.isArchived {
                    AddToRoleSection(model: record, language: language)
                }
                CandidateNotesSection(model: record, language: language)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("candidate.title"))
        .task {
            await model.open(id)
            await record.load()
            await cv.activateIfNeeded()
        }
        .refreshable {
            await model.open(id, fresh: false)
            await cv.activateIfNeeded()
        }
        .quickLookPreview(Bindable(cv).previewURL)
        .onDisappear { model.pauseCV(id) }
        .sheet(item: $editing) { form in
            CandidateEditView(form: form, language: language) { editing = nil }
        }
        .sheet(item: $moving) { target in
            StageMoveSheet(model: model, target: target, language: language)
        }
        .sheet(isPresented: Binding(get: { scheduling != nil }, set: {
            if !$0 {
                scheduling = nil
            }
        })) {
            if let scheduling {
                InterviewFormView(form: scheduling, language: language) { self.scheduling = nil }
            }
        }
    }

    private func about(_ candidate: HiringCandidate) -> some View {
        Section {
            FiveRecordRow(
                candidate.name, leading: BoardRecordPresentation.leading(candidate.name)
            ) {
                if candidate.isWarm {
                    FiveStatusBadge(accent: copy("candidate.warm"))
                }
            }
            .accessibilityAddTraits(.isHeader)
            if candidate.isArchived {
                HiringNote(copy("candidate.isArchived"), symbol: "archivebox")
            }
            HiringFact(copy("candidate.jobTitle"), candidate.title)
            HiringFact(copy("candidate.company"), candidate.company)
            HiringFact(copy("form.city"), candidate.city)
            HiringFact(copy("form.experience"), candidate.experience)
            HiringFact(copy("form.skills"), candidate.skills.joined(separator: " · "))
            HiringFact(copy("candidate.source"), candidate.source.map(copy.channel))
            HiringFact(copy("candidate.notice"), candidate.noticePeriod)
        }
    }

    @ViewBuilder
    private func contact(_ candidate: HiringCandidate) -> some View {
        if candidate.email != nil || candidate.phone != nil {
            Section(copy("candidate.contact")) {
                if let email = candidate.email {
                    contactRow("candidate.email", email, "envelope", ContactLink.mail(email))
                }
                if let phone = candidate.phone {
                    contactRow("candidate.phone", phone, "phone", ContactLink.call(phone))
                }
            }
        }
    }

    @ViewBuilder
    private func contactRow(_ key: String, _ value: String, _ symbol: String, _ url: URL?) -> some View {
        HiringFact(copy(key), FiveLocalization.isolateLTR(value))
            .textSelection(.enabled)
        if let url {
            Link(destination: url) {
                Label(copy("\(key).action"), systemImage: symbol)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityIdentifier(symbol == "phone" ? "candidate-call" : "candidate-mail")
        }
    }

    @ViewBuilder
    private func pay(_ candidate: HiringCandidate) -> some View {
        if candidate.currentSalary != nil || candidate.expectedSalary != nil {
            Section(copy("candidate.pay")) {
                HiringFact(copy("candidate.currentSalary"), candidate.currentSalary.map(copy.amount))
                HiringFact(copy("candidate.expectedSalary"), candidate.expectedSalary.map(copy.amount))
            }
        }
    }

    private func applications(_ detail: HiringCandidateDetail) -> some View {
        Section(copy("candidate.applications")) {
            if detail.applications.isEmpty {
                HiringNote(copy("candidate.noApplications"))
            }
            ForEach(detail.applications.sorted { $0.createdAt > $1.createdAt }) { application in
                applicationRow(detail.candidate, application)
            }
        }
    }

    @ViewBuilder
    private func applicationRow(_ candidate: HiringCandidate, _ application: HiringApplication) -> some View {
        let role = model.roleTitle(application.roleID) ?? copy("candidate.unknownRole")
        HiringRowText(title: role, lines: [
            copy.stage(application.stage),
            copy.format("candidate.inStage", copy.date(application.enteredStageAt)),
            copy.format("candidate.applied", copy.date(application.createdAt)),
            application.sourceChannel.map(copy.channel),
            application.matchScore.map { copy.format("candidate.match", copy.amount($0)) },
            application.isArchived ? copy("candidate.isArchived") : nil,
        ])
        if model.detail.problem == nil, !model.detail.isLoading {
            NavigationLink(copy("offer.title")) {
                ApplicationOfferPage(
                    parent: model, candidateID: candidate.id, roleID: application.roleID,
                    applicationID: application.id, language: language
                )
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityLabel(copy.format("offer.openRole", role))
            .accessibilityIdentifier("candidate-offer-\(application.id.uuidString.lowercased())")
            if !candidate.isArchived, !application.isArchived, model.context.has(.hiring) {
                stageHistoryLink(candidate, application: application, role: role)
            }
            if model.interviews.list.value != nil, model.interviews.list.problem == nil {
                NavigationLink(copy("interviews.title")) {
                    ApplicationInterviewsPage(
                        model: model.applicationInterviewHistory(candidate: candidate.id, application: application),
                        language: language
                    )
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(copy.format("applicationInterview.open", role))
                .accessibilityIdentifier("candidate-interviews-\(application.id.uuidString.lowercased())")
            }
        }
        NavigationLink(copy("scorecards.title")) {
            ScorecardsPage(
                model: model, candidate: candidate.id, application: application.id, language: language
            )
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityIdentifier("candidate-scorecards")
        applicationActions(candidate, application)
    }

    private func stageHistoryLink(
        _ candidate: HiringCandidate, application: HiringApplication, role: String
    ) -> some View {
        NavigationLink(copy("stageHistory.title")) {
            ApplicationStageHistoryPage(
                parent: model, selection: ApplicationStageSelection(candidate: candidate, application: application),
                language: language
            )
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .accessibilityLabel(copy.format("stageHistory.open", role))
        .accessibilityIdentifier("candidate-stage-history-\(application.id.uuidString.lowercased())")
    }

    @ViewBuilder
    private func applicationActions(_ candidate: HiringCandidate, _ application: HiringApplication) -> some View {
        if !application.isArchived, !candidate.isArchived {
            if model.isBusy(application.id) {
                HiringNote(copy("move.busy"))
            } else if model.admission.stageMoves.contains(application.id) {
                Button(copy("move.title")) {
                    moving = StageMoveTarget(candidate: candidate, application: application)
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("candidate-move")
            }
            if model.interviews.list.value != nil {
                Button(copy("interview.schedule")) {
                    scheduling = model.interviews.form(for: .init(
                        applicationID: application.id, candidateName: candidate.name,
                        candidateEmail: candidate.email, roleTitle: model.roleTitle(application.roleID)
                    ))
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("candidate-schedule")
            }
        }
    }
}

enum ContactLink {
    static func mail(_ address: String) -> URL? {
        guard address.contains("@"), !address.contains(where: \.isWhitespace) else { return nil }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        return parts.url
    }

    static func call(_ number: String) -> URL? {
        let digits = HiringInput.western(number).filter { $0.isASCII && ($0.isNumber || $0 == "+") }
        return digits.count < 5 ? nil : URL(string: "tel:" + digits)
    }
}
