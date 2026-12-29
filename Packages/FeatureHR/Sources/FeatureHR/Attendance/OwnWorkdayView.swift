import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

/// The planned workday is shown separately from punches and correction receipts.
struct OwnWorkdayView: View {
    let model: OwnWorkdayModel
    let copy: AttendanceCopy

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            LiveStateView(model.schedule, language: copy.language, retry: model.load) { _ in
                if let workday = model.currentWorkday(on: WorkplaceTime.day(of: timeline.date)) {
                    details(workday)
                } else {
                    EmployeeNote(text: copy("workday.unavailable"))
                    if model.isAdmitted {
                        Button(LiveCopy.retry(copy.language)) { Task { await model.load() } }
                            .frame(minHeight: CGFloat.five.minTapTarget)
                    }
                }
            }
        }
        .accessibilityIdentifier("own-workday")
    }

    private func workdayDate(_ workday: OwnWorkday) -> some View {
        Label(copy.day(workday.day), systemImage: "calendar")
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
    }

    private func plannedState(_ workday: OwnWorkday) -> some View {
        FiveStatusBadge(accent: copy("workday.state.\(workday.state.rawValue)"))
            .accessibilityIdentifier("own-workday-state")
    }

    private func details(_ workday: OwnWorkday) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: CGFloat.five.space8) {
                    workdayDate(workday)
                    Spacer(minLength: CGFloat.five.space4)
                    plannedState(workday)
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    workdayDate(workday)
                    plannedState(workday)
                }
            }
            if workday.state == .working {
                if let name = workday.name, !name.isEmpty {
                    Text(name).font(Font.five.secondary)
                }
                if let hours = workday.hours {
                    Divider()
                    LabeledContent(copy("workday.start"), value: copy.wallClock(hours.start))
                    if let end = hours.end {
                        LabeledContent(copy("workday.end"), value: copy.wallClock(end))
                    }
                    LabeledContent(
                        copy("workday.plannedHours"),
                        value: FiveLocale.formatDecimal(Decimal(hours.dailyHours), locale: copy.language.locale)
                    )
                } else {
                    EmployeeNote(text: copy("workday.hoursUnavailable"))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
