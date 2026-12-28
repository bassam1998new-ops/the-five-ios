import CoreNetwork
import DesignSystem
import SwiftUI

/// The month counts already returned by the personal attendance reader. The
/// caller controls whether this section exists; missing reads never become zero.
struct MonthPersonalSummary: View {
    let value: AttendanceMonth
    let copy: AttendanceCopy
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            if typeSize.isAccessibilitySize {
                VStack(spacing: CGFloat.five.space8) { counts }
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: CGFloat.five.space8) {
                    counts
                }
            }
            FiveMetricTile(copy("summary.worked"), value: copy.duration(minutes: value.totalMinutes), symbol: "clock")
        }
    }

    @ViewBuilder
    private var counts: some View {
        FiveMetricTile(copy("summary.present"), value: copy.number(value.present))
        FiveMetricTile(copy("summary.late"), value: copy.number(value.late))
        FiveMetricTile(copy("summary.absent"), value: copy.number(value.absent))
        FiveMetricTile(copy("summary.leave"), value: copy.number(value.leave))
    }
}
