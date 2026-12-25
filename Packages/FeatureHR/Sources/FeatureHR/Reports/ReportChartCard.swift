import DesignSystem
import SwiftUI

/// One report: its title and bars, or why there are none.
struct ReportChartCard: View {
    let title: String
    let data: FiveChartData
    let copy: ReportChartsCopy
    /// Said instead of bars when there is nothing in them.
    var empty: String?

    var body: some View {
        EmployeeCard(title: title) {
            if let empty {
                EmployeeNote(text: empty)
            } else {
                FiveBarChart(data, numbersTitle: copy.text("chart.numbers"))
            }
        }
    }
}
