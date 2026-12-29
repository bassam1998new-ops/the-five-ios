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
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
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
                FiveButton(
                    copy(intake?.write.unconfirmedDraft == nil ? "intake.title" : "intake.resume"),
                    systemName: "plus"
                ) {
                    intake = intake ?? CandidateIntakeModel(parent: model)
                    showsIntake = true
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("candidate-new")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CGFloat.five.space8) { candidateFilters }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: CGFloat.five.space8) { candidateFilters }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var candidateFilters: some View {
        if model.seesArchived {
            BoardMenuFilter(
                title: copy("candidates.show"), selection: $model.showsArchived, options: [false, true],
                name: { copy($0 ? "candidates.archived" : "candidates.active") }
            )
            .accessibilityIdentifier("candidate-archived-filter")
        }
        BoardMenuFilter(
            title: copy("candidates.stage"), selection: $model.stageFilter,
            options: [nil] + HiringStage.known.map(Optional.some),
            name: { $0.map(copy.stage) ?? copy("filter.allStages") }
        )
        .accessibilityIdentifier("candidate-stage-filter")
        RoleFilterPicker(model: model, copy: copy)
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
            BoardMenuFilter(
                title: copy("candidates.role"), selection: $model.roleFilter,
                options: [nil] + roles.map { Optional.some($0.id) },
                name: { id in
                    guard let id else { return copy("filter.allRoles") }
                    return roles.first { $0.id == id }?.title ?? copy("candidate.unknownRole")
                }
            )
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
