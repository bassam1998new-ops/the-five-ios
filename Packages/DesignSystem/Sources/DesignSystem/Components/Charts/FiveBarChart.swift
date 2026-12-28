import SwiftUI
#if canImport(Charts)
import Charts
#endif

/// Bars, with the same numbers as a list under them for VoiceOver and large type.
public struct FiveBarChart: View {
    private let data: FiveChartData
    private let numbersTitle: String
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    public init(_ data: FiveChartData, numbersTitle: String) {
        self.data = data
        self.numbersTitle = numbersTitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            #if canImport(Charts)
            marks
                .frame(height: height)
                .accessibilityHidden(true)
            #endif
            DisclosureGroup(numbersTitle) {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    ForEach(data.entries) { entry in
                        row(entry)
                    }
                }
                .padding(.top, CGFloat.five.space8)
            }
            .font(Font.five.secondary)
        }
    }

    private func row(_ entry: FiveChartData.Entry) -> some View {
        VStack(alignment: .leading) {
            Text(entry.title)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(data.reading(entry))
                .font(Font.five.rowTitle)
                .monospacedDigit()
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    #if canImport(Charts)
    private var height: CGFloat {
        switch data.layout {
        case .columns: 200 * scale
        case .rows: CGFloat(data.entries.count * max(data.series.count, 1)) * 28 * scale + 48
        }
    }

    private var marks: some View {
        Chart {
            ForEach(data.series.indices, id: \.self) { index in
                ForEach(data.entries) { entry in
                    if let amount = entry.values[index].amount {
                        bar(entry.id, amount, data.series[index].name)
                    }
                }
            }
        }
        .chartForegroundStyleScale(domain: data.series.map(\.name), range: data.series.map { color($0.tone) })
        .chartLegend(data.series.count > 1 ? .visible : .hidden)
        .chartXAxis { axisMarks }
        .chartYAxis { axisMarks }
    }

    @ChartContentBuilder
    private func bar(_ id: String, _ amount: Double, _ series: String) -> some ChartContent {
        switch data.layout {
        case .columns:
            BarMark(x: .value("entry", id), y: .value("amount", amount))
                .foregroundStyle(by: .value("series", series))
                .position(by: .value("series", series))
        case .rows:
            BarMark(x: .value("amount", amount), y: .value("entry", id))
                .foregroundStyle(by: .value("series", series))
                .position(by: .value("series", series))
        }
    }

    /// One axis holds entries and the other amounts, whichever way the bars run.
    private var axisMarks: some AxisContent {
        AxisMarks { value in
            AxisGridLine()
            AxisValueLabel {
                if let id = value.as(String.self) {
                    Text(axisLabel(id))
                } else if let amount = value.as(Double.self) {
                    Text(amount.formatted(.number.locale(Locale(identifier: "en_US"))))
                }
            }
        }
    }

    /// A long run of columns names only every few of them.
    private func axisLabel(_ id: String) -> String {
        let step = data.layout == .columns ? max(1, data.entries.count / 6) : 1
        guard let index = data.entries.firstIndex(where: { $0.id == id }), index.isMultiple(of: step) else { return "" }
        return data.entries[index].axis
    }

    private func color(_ tone: FiveChartData.Tone) -> Color {
        switch tone {
        case .primary: Color.five.primaryAction
        case .info: Color.five.info
        case .success: Color.five.success
        case .warning: Color.five.warning
        }
    }
    #endif
}
