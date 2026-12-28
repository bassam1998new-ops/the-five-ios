import CoreNetwork
import DesignSystem
import SwiftUI

/// The caller's recorded Cairo day, with a separate unreadable and not-started state.
struct HomeTodayCard: View {
    let model: EmployeeHomeModel
    let copy: AttendanceCopy

    var body: some View {
        EmployeeCard(title: text("home.today"), page: .employee(.attendance)) {
            LiveStateView(
                model.recordedDay, language: copy.language, retry: { await model.loadToday() }, content: details
            )
        }
        .accessibilityIdentifier("home-today")
    }

    private func details(_ detail: AttendanceDayDetail) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(copy.state(detail.day.state))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            punch("home.today.in", detail.day.checkInAt)
            punch("home.today.out", detail.day.checkOutAt)
            if detail.correctionPending {
                EmployeeNote(text: copy("day.correctionPending"))
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func punch(_ key: String, _ date: Date?) -> some View {
        if let date {
            ViewThatFits(in: .horizontal) {
                HStack {
                    label(key)
                    Spacer(minLength: CGFloat.five.space8)
                    time(date)
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    label(key)
                    time(date)
                }
            }
        }
    }

    private func label(_ key: String) -> some View {
        Text(text(key))
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
    }

    private func time(_ date: Date) -> some View {
        Text(copy.time(date))
            .font(Font.five.rowTitle)
            .foregroundStyle(Color.five.ink)
    }

    private func text(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: copy.language, table: "EmployeeHome")
    }
}
