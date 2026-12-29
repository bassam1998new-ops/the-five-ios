import CoreNetwork
import DesignSystem
import SwiftUI

/// The selected application's actually recorded chronology, never a workflow or mutation.
struct ApplicationStageHistoryPage: View {
    @State private var model: ApplicationStageHistoryModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    let language: FiveAppLanguage

    init(parent: CandidatesModel, selection: ApplicationStageSelection, language: FiveAppLanguage) {
        _model = State(initialValue: ApplicationStageHistoryModel(parent: parent, selection: selection))
        self.language = language
    }

    private var copy: HiringCopy { HiringCopy(language: language) }
    private var active: Bool { visible && scenePhase == .active }

    var body: some View {
        List {
            switch model.phase {
            case .idle, .loading:
                ProgressView(copy("stageHistory.loading"))
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .accessibilityIdentifier("stage-history-loading")
            case .current:
                if let snapshot = model.snapshot {
                    history(snapshot)
                } else {
                    failure(APIProblem(.denied))
                }
            case let .failed(problem):
                failure(problem)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("stageHistory.title"))
        .onAppear { visible = true }
        .task(id: active) {
            if active { await model.activate() }
        }
        .refreshable {
            if active { await model.reload() }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { model.pause() }
        }
        .onDisappear {
            visible = false
            model.pause()
        }
        .accessibilityIdentifier("application-stage-history")
    }

    @ViewBuilder
    private func history(_ snapshot: ApplicationStageHistoryModel.Snapshot) -> some View {
        Section(copy("stageHistory.recorded")) {
            if snapshot.events.isEmpty {
                HiringNote(copy("stageHistory.empty"), symbol: "clock")
                    .accessibilityIdentifier("stage-history-empty")
            }
            ForEach(snapshot.events) { event in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    HiringFact(copy("stageHistory.from"), event.from.map(stage) ?? copy("stageHistory.notRecorded"))
                    HiringFact(copy("stageHistory.to"), stage(event.to))
                    Text(copy.format("time.cairo", copy.date(event.at, time: true)))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("stage-history-event")
            }
            if snapshot.nextOffset != nil {
                Text(copy.format("stageHistory.partial", copy.number(snapshot.events.count)))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("stage-history-partial")
                Button(copy("stageHistory.more")) { Task { await model.more() } }
                    .disabled(model.isLoadingMore)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("stage-history-more")
            }
        }
        Section {
            HiringNote(copy("stageHistory.readOnly"))
        }
    }

    private func stage(_ value: HiringStage) -> String {
        if case let .other(code) = value {
            return copy.format("stageHistory.unknown", FiveLocalization.isolateLTR(code))
        }
        return copy.stage(value)
    }

    private func failure(_ problem: APIProblem) -> some View {
        Section {
            HiringNote(copy(problem.kind == .conflict ? "stageHistory.changed" : "stageHistory.unavailable"))
                .accessibilityIdentifier("stage-history-unavailable")
            if model.canRetry {
                Button(LiveCopy.retry(language)) { Task { await model.reload() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
            } else {
                Text(copy("stageHistory.reopen"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
    }
}
