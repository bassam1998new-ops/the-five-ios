import CoreNetwork
import DesignSystem
import SwiftUI

struct AssetCustodyHistorySection: View {
    let model: AssetCustodyHistoryModel
    let copy: WorkCopy
    let refresh: () async -> Void

    var body: some View {
        Section(copy("history.title")) {
            if !model.isCurrent {
                message("history.unavailable")
            } else if let events = model.events {
                if events.isEmpty {
                    message("history.empty")
                } else {
                    ForEach(events) { event in row(event) }
                }
                if model.isBounded {
                    message("history.bounded")
                } else if model.hasMore {
                    if let problem = model.problem {
                        LiveProblemView(problem: problem, language: copy.language, retry: model.more)
                    } else {
                        Button(copy("history.more")) { Task { await model.more() } }
                            .disabled(model.isLoading)
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .accessibilityIdentifier("asset-history-more")
                    }
                }
                if model.isLoading { ProgressView() }
            } else if model.isLoading {
                ProgressView(FiveLocalization.text("common.loading", language: copy.language))
            } else if let problem = model.problem {
                LiveProblemView(problem: problem, language: copy.language, retry: refresh)
            } else {
                message("history.unavailable")
            }
        }
        // This read is independent of a business mutation's original receipt and parent refresh.
        // Only the confirmed selected version starts a new history task.
        .task(id: model.selectionID) { await model.reload() }
    }

    private func row(_ event: AssetCustodyEvent) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy("history.kind.\(event.kind.rawValue)"))
                .font(Font.five.headline)
            Text("\(copy.day(of: event.at)) · \(copy.time(of: event.at))")
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            if event.employeeID != nil {
                Text(event.employeeName ?? copy("history.personUnavailable"))
            }
            if let note = event.note, !note.isEmpty { Text(note) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("asset-history-event")
    }

    private func message(_ key: String) -> some View {
        Text(copy(key))
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
