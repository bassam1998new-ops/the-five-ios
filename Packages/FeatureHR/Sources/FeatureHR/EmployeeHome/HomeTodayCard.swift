import CoreNetwork
import DesignSystem
import SwiftUI

/// The caller's recorded Cairo day, with a separate unreadable and not-started state.
struct HomeTodayCard: View {
    let model: EmployeeHomeModel
    let copy: AttendanceCopy

    var body: some View {
        EmployeeBoardCard(accent: Color.five.primaryAction) {
            if model.recordedDay.value == nil {
                title
            }
            LiveStateView(
                model.recordedDay, language: copy.language, retry: { await model.loadToday() }, content: details
            )
        }
        .accessibilityIdentifier("home-today")
    }

    private func details(_ detail: AttendanceDayDetail) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: CGFloat.five.space8) {
                    title
                    Spacer(minLength: CGFloat.five.space4)
                    state(detail.day.state)
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    title
                    state(detail.day.state)
                }
            }
            if detail.day.checkInAt != nil || detail.day.checkOutAt != nil {
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: CGFloat.five.space16) {
                        punches(detail.day)
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                        punches(detail.day)
                    }
                }
            }
            if detail.correctionPending {
                EmployeeNote(text: copy("day.correctionPending"))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Label(text("home.today"), systemImage: "clock")
            .font(Font.five.headline)
            .foregroundStyle(Color.five.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func state(_ state: AttendanceState) -> some View {
        FiveStatusBadge(kind: EmployeeRecordTone.attendance(state), label: copy.state(state))
    }

    @ViewBuilder
    private func punches(_ day: AttendanceDay) -> some View {
        punch("home.today.in", day.checkInAt)
        punch("home.today.out", day.checkOutAt)
    }

    @ViewBuilder
    private func punch(_ key: String, _ date: Date?) -> some View {
        if let date {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(text(key))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(copy.time(date))
                    .font(Font.five.title)
                    .monospacedDigit()
                    .foregroundStyle(Color.five.ink)
            }
        }
    }

    private func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: copy.language, table: "EmployeeHome")
    }
}
