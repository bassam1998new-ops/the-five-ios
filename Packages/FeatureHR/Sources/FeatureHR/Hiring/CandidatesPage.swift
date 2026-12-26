import CoreNetwork
import DesignSystem
import SwiftUI

struct CandidatesPage: View {
    private let language: FiveAppLanguage
    @State private var model: CandidatesModel
    @State private var selected: UUID?
    @State private var showsInterviews = false
    @State private var intake: CandidateIntakeModel?
    @State private var showsIntake = false
    @State private var intakeRecord: UUID?

    init(context: HRFeatureContext) {
        language = context.language
        _model = State(initialValue: CandidatesModel(context: context))
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            StageMoveNotices(model: model, language: language)
            if model.pages.hasLoaded {
                filters
            }
            results
        }
        .searchable(text: $model.query, prompt: copy("candidates.search"))
        .refreshable { await model.reload() }
        .task(id: model.question) { await model.questionChanged() }
        .task { await model.askForArchived() }
        .navigationDestination(item: $selected) { id in
            CandidateDetailView(model: model, id: id, language: language)
        }
        .navigationDestination(isPresented: $showsInterviews) {
            InterviewsView(model: model.interviews, language: language)
        }
        .sheet(isPresented: $showsIntake, onDismiss: closeIntake) {
            if let intake {
                CandidateIntakeView(
                    form: intake, language: language, close: { showsIntake = false }, open: { id in
                        intakeRecord = id
                        showsIntake = false
                    }
                )
            }
        }
        .accessibilityIdentifier("hiring-candidates")
    }

    private func closeIntake() {
        if intake?.write.unconfirmedDraft == nil { intake = nil }
        if let intakeRecord {
            selected = intakeRecord
            self.intakeRecord = nil
        }
    }

    private var filters: some View {
        Section {
            InterviewsLink(model: model, copy: copy) { showsInterviews = true }
            if model.mayAddCandidate, model.list.value != nil, !model.showsArchived {
                Button(copy(intake?.write.unconfirmedDraft == nil ? "intake.title" : "intake.resume")) {
                    intake = intake ?? CandidateIntakeModel(parent: model)
                    showsIntake = true
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("candidate-new")
            }
            if model.seesArchived {
                Picker(copy("candidates.show"), selection: $model.showsArchived) {
                    Text(copy("candidates.active")).tag(false)
                    Text(copy("candidates.archived")).tag(true)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("candidate-archived-filter")
            }
            Picker(copy("candidates.stage"), selection: $model.stageFilter) {
                Text(copy("filter.allStages")).tag(HiringStage?.none)
                ForEach(HiringStage.known, id: \.self) { stage in
                    Text(copy.stage(stage)).tag(HiringStage?.some(stage))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("candidate-stage-filter")
            RoleFilterPicker(model: model, copy: copy)
        }
    }

    private var results: some View {
        Section {
            if model.list.value == nil || model.list.problem != nil {
                LiveStateView(model.list, language: language, retry: { await model.reload() }, content: { _ in
                    EmptyView()
                })
            }
            if let list = model.list.value {
                rows(list)
            }
        }
    }

    private func emptyKey(_ list: HiringCandidateList) -> String {
        guard list.candidates.isEmpty, !model.isFiltered else { return "list.noMatch" }
        return model.showsArchived ? "candidates.noneArchived" : "candidates.empty"
    }

    @ViewBuilder
    private func rows(_ list: HiringCandidateList) -> some View {
        if model.rows.isEmpty {
            HiringNote(copy(emptyKey(list)))
                .accessibilityIdentifier("candidates-empty")
        }
        ForEach(model.rows) { candidate in
            Button {
                selected = candidate.id
            } label: {
                CandidateRow(candidate: candidate, copy: copy)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("candidate-row")
        }
        HiringMore(pages: model.pages, language: language) { await model.loadMore() }
    }
}

struct RoleFilterPicker: View {
    @Bindable var model: CandidatesModel
    let copy: HiringCopy

    var body: some View {
        if let roles = model.roles.value?.roles, !roles.isEmpty {
            Picker(copy("candidates.role"), selection: $model.roleFilter) {
                Text(copy("filter.allRoles")).tag(UUID?.none)
                ForEach(roles) { role in
                    Text(role.title).tag(UUID?.some(role.id))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("candidate-role-filter")
        }
    }
}

/// Stages being read, or why they could not be.
struct StageLoading: View {
    let model: CandidatesModel
    let language: FiveAppLanguage

    var body: some View {
        if let problem = model.indexProblem {
            LiveProblemView(problem: problem, language: language) { await model.loadStages() }
        } else {
            ProgressView(HiringCopy(language: language)("pipeline.loading"))
                .frame(maxWidth: .infinity, minHeight: 120)
                .accessibilityIdentifier("pipeline-loading")
        }
    }
}
