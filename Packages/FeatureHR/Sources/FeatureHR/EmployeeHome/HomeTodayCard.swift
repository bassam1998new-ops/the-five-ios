import CoreNetwork
import DesignSystem
import SwiftUI

/// Today's punches. The page leaves it out when there is nothing to show.
struct HomeTodayCard: View {
    let today: TodayAttendance
    let copy: AttendanceCopy

    var body: some View {
        EmployeeCard(title: text("home.today"), page: .employee(.attendance)) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                if let state = today.state {
                    Text(copy.state(state))
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                }
                punch("home.today.in", today.checkedInAt)
                punch("home.today.out", today.checkedOutAt)
            }
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("home-today")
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
