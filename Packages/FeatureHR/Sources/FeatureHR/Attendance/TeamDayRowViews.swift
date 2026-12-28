import CoreNetwork
import DesignSystem
import SwiftUI

/// The state and clock readings of one day, shared by the day list and a person's month.
struct TeamReadings: View {
    let state: TeamDayState
    let firstIn: String?
    let lastOut: String?
    let lateMinutes: Int?
    let copy: AttendanceCopy

    var body: some View {
        Text(copy.state(state))
            .font(Font.five.secondary.weight(.semibold))
            .foregroundStyle(Color.five.ink)
        if let firstIn {
            Text("\(copy("day.checkIn")): \(copy.wallClock(firstIn))")
        }
        if let lastOut {
            Text("\(copy("day.checkOut")): \(copy.wallClock(lastOut))")
        }
        if let lateMinutes, lateMinutes > 0 {
            Text("\(copy("team.lateBy")): \(copy.duration(minutes: lateMinutes))")
        }
    }
}

struct TeamDayRowView: View {
    let row: TeamDayRow
    let copy: AttendanceCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(row.name)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
            TeamReadings(
                state: row.state, firstIn: row.firstIn, lastOut: row.lastOut, lateMinutes: row.lateMinutes,
                copy: copy
            )
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
