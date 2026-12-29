import CoreNetwork
import DesignSystem
import SwiftUI

/// The board on a phone: pick a stage, see who is in it.
struct PipelinePage: View {
    private let language: FiveAppLanguage
    @State private var model: CandidatesModel
    @State private var selected: UUID?
    @State private var moving: StageMoveTarget?
    @State private var showsInterviews = false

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
            if model.list.value == nil || model.list.problem != nil {
                LiveStateView(model.list, language: language, retry: { await reload() }, content: { _ in
                    EmptyView()
                })
            }
            if model.pages.hasLoaded {
                controls
            }
            if model.list.value != nil {
                stageRows
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .refreshable { await reload() }
        .task(id: model.roleFilter) {
            // Coming back from a candidate does not read every stage again.
            await model.reload(atLeast: CandidatesModel.indexLimit)
            if model.list.value != nil, !model.hasStages {
                await model.loadStages()
            }
        }
        .navigationDestination(item: $selected) { id in
            CandidateDetailView(model: model, id: id, language: language)
        }
        .navigationDestination(isPresented: $showsInterviews) {
            InterviewsView(model: model.interviews, language: language)
        }
        .sheet(item: $moving) { target in
            StageMoveSheet(model: model, target: target, language: language)
        }
        .accessibilityIdentifier("hiring-pipeline")
    }

    private func reload() async {
        await model.reload(atLeast: CandidatesModel.indexLimit)
        if model.list.value != nil {
            await model.loadStages()
        }
    }

    private var controls: some View {
        Section {
            InterviewsLink(model: model, copy: copy) { showsInterviews = true }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CGFloat.five.space8) { filters }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: CGFloat.five.space8) { filters }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var filters: some View {
        RoleFilterPicker(model: model, copy: copy)
        BoardMenuFilter(
            title: copy("candidates.stage"), selection: $model.boardStage,
            options: model.stages, name: title
        )
        .accessibilityIdentifier("pipeline-stage-picker")
    }

    private func title(_ stage: HiringStage) -> String {
        guard model.hasStages else { return copy.stage(stage) }
        return copy.format("pipeline.stageCount", copy.stage(stage), copy.number(model.entries(stage).count))
    }

    private var stageRows: some View {
        Section {
            if !model.hasStages {
                StageLoading(model: model, language: language)
            } else {
                let entries = model.entries(model.boardStage)
                if entries.isEmpty {
                    HiringNote(copy("pipeline.empty"))
                        .accessibilityIdentifier("pipeline-empty")
                }
                ForEach(entries) { entry in
                    row(entry)
                }
                if model.stagesArePartial {
                    HiringNote(copy("pipeline.partial"))
                }
            }
        } header: {
            FiveSectionHeading(copy.stage(model.boardStage))
        }
    }

    @ViewBuilder
    private func row(_ entry: CandidatesModel.Entry) -> some View {
        Button {
            selected = entry.candidate.id
        } label: {
            FiveRecordRow(
                entry.candidate.name, subtitle: model.roleTitle(entry.application.roleID),
                detail: copy.format("candidate.inStage", copy.date(entry.application.enteredStageAt)),
                leading: BoardRecordPresentation.leading(entry.candidate.name), showsChevron: true
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pipeline-row")
        if model.isBusy(entry.id) {
            HiringNote(copy("move.busy"))
        } else if model.admission.stageMoves.contains(entry.id) {
            Button(copy("move.title")) {
                moving = StageMoveTarget(candidate: entry.candidate, application: entry.application)
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityLabel(copy.format("move.named", entry.candidate.name))
            .accessibilityIdentifier("pipeline-move")
        }
    }
}
