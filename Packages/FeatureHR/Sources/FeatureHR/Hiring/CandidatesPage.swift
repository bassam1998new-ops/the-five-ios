import CoreNetwork
import DesignSystem
import SwiftUI

struct CandidatesPage: View {
    private let language: FiveAppLanguage
    @State private var model: CandidatesModel
    @State private var selected: UUID?
    @State private var showsInterviews = false

    init(context: HRFeatureContext) {
        language = context.language
        _model = State(initialValue: CandidatesModel(context: context))
    }

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private var needsStages: Bool {
        model.stageFilter != nil || model.roleFilter != nil
    }

    var body: some View {
        List {
            StageMoveNotices(model: model, language: language)
            if model.list.value != nil {
                filters
            }
            results
        }
        .searchable(text: $model.query, prompt: copy("candidates.search"))
        .refreshable { await reload() }
        .task { await reload() }
        .onChange(of: needsStages) {
            if needsStages, !model.hasStages {
                Task { await model.loadStages() }
            }
        }
        .navigationDestination(item: $selected) { id in
            CandidateDetailView(model: model, id: id, language: language)
        }
        .navigationDestination(isPresented: $showsInterviews) {
            InterviewsView(model: model.interviews, language: language)
        }
        .accessibilityIdentifier("hiring-candidates")
    }

    private func reload() async {
        await model.reload()
        if needsStages {
            await model.loadStages()
        }
    }

    private var filters: some View {
        Section {
            InterviewsLink(model: model, copy: copy) { showsInterviews = true }
            Picker(copy("candidates.show"), selection: $model.showsArchived) {
                Text(copy("candidates.active")).tag(false)
                Text(copy("candidates.archived")).tag(true)
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("candidate-archived-filter")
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
                LiveStateView(model.list, language: language, retry: { await reload() }, content: { _ in
                    EmptyView()
                })
            }
            if let list = model.list.value {
                if needsStages, !model.hasStages {
                    StageLoading(model: model, language: language)
                } else {
                    rows(list)
                }
            }
        }
    }

    @ViewBuilder
    private func rows(_ list: HiringCandidateList) -> some View {
        if model.rows.isEmpty {
            HiringNote(copy(list.candidates.isEmpty ? "candidates.empty" : "list.noMatch"))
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
        if needsStages ? model.stagesArePartial : list.total > list.candidates.count {
            let shown = needsStages
                ? min(list.candidates.count, CandidatesModel.indexLimit) : list.candidates.count
            HiringNote(copy.format("list.partial", copy.number(shown), copy.number(list.total)))
        }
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
