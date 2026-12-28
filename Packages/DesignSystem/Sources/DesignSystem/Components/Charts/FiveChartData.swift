/// The numbers of one bar chart. Each comes with its words, so the chart and its text never differ.
public struct FiveChartData: Equatable, Sendable {
    public enum Tone: Sendable {
        case primary
        case info
        case success
        case warning
    }

    /// Columns for a run of time, rows for named things.
    public enum Layout: Sendable {
        case columns
        case rows
    }

    public struct Series: Equatable, Sendable {
        public let name: String
        public let tone: Tone

        public init(name: String, tone: Tone) {
            self.name = name
            self.tone = tone
        }
    }

    public struct Value: Equatable, Sendable {
        /// Nil when nothing was counted: no bar is drawn, and `text` says so.
        public let amount: Double?
        public let text: String

        public init(amount: Double?, text: String) {
            self.amount = amount
            self.text = text
        }
    }

    public struct Entry: Equatable, Sendable, Identifiable {
        public let id: String
        /// Short, under the axis.
        public let axis: String
        public let title: String
        /// One for each series, in their order.
        public let values: [Value]
        /// Said after the values, never drawn.
        public let detail: String?

        public init(id: String, axis: String, title: String, values: [Value], detail: String? = nil) {
            self.id = id
            self.axis = axis
            self.title = title
            self.values = values
            self.detail = detail
        }
    }

    public let layout: Layout
    public let series: [Series]
    public let entries: [Entry]

    public init(layout: Layout, series: [Series], entries: [Entry]) {
        self.layout = layout
        self.series = series
        self.entries = entries
    }

    /// Everything one entry's bars say, in words.
    public func reading(_ entry: Entry) -> String {
        let values = zip(series, entry.values).map { "\($0.name): \($1.text)" }
        return (values + [entry.detail].compactMap(\.self)).joined(separator: " · ")
    }
}
