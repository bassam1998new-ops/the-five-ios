import CoreNetwork
import DesignSystem
import SwiftUI

struct SelectedTeamDaySection: View {
    let model: SelectedTeamDayModel
    let copy: AttendanceCopy

    var body: some View {
        if let selected = model.selected, model.isCurrent {
            TimelineView(.everyMinute) { timeline in
                section(selected, evaluated: WorkplaceTime.day(of: timeline.date))
            }
            .task(id: selected) { await model.load() }
        }
    }

    private func section(_ selected: String, evaluated: String) -> some View {
        Section(copy("team.selectedDay")) {
            Text(copy.day(selected))
                .font(Font.five.headline)
                .accessibilityIdentifier("team-selected-day-date")
            if let fact = model.currentDay(on: evaluated) {
                TeamDayRowView(row: fact.person, copy: copy)
                    .accessibilityIdentifier("team-selected-day-record")
                if ManualAttendanceEligibility.isReviewDate(selected, evaluatedOn: evaluated) {
                    eligibility(evaluated)
                }
            } else if model.day.isLoading {
                ProgressView()
                    .accessibilityIdentifier("team-selected-day-loading")
            } else {
                Text(copy("team.selectedUnavailable"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("team-selected-day-unavailable")
                Button(LiveCopy.retry(copy.language)) { Task { await model.load() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        }
    }

    @ViewBuilder
    private func eligibility(_ evaluated: String) -> some View {
        switch model.eligibility.visibleSnapshot(on: evaluated) {
        case let .reviewFact(fact):
            FiveMetricTile(
                copy("team.reviewEligibility"), value: copy(
                    fact.reviewEligible ? "team.reviewEligible" : "team.reviewIneligible"
                )
            )
            .accessibilityIdentifier("team-manual-eligibility")
            Text(copy("team.reviewOnly"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        case .loading:
            ProgressView()
        case .unavailable:
            Text(copy("team.reviewUnavailable"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("team-manual-eligibility-unavailable")
        case .idle, .retired:
            EmptyView()
        }
    }
}
