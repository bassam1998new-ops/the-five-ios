import Foundation
import SwiftUI

/// A pair of Gregorian calendar dates, represented at midnight UTC.
/// An explicit calendar keeps a date-only selection stable when locale or device time zone changes.
public struct FiveFormDateRange: Equatable, Sendable {
    public private(set) var start: Date
    public private(set) var end: Date

    public init(start: Date, end: Date) {
        self.start = Self.calendar.startOfDay(for: start)
        self.end = Self.calendar.startOfDay(for: end)
    }

    public var isChronological: Bool {
        start <= end
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    public static func display(_ date: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: locale)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("yMMMd")
        return formatter.string(from: date)
    }

    mutating func changeStart(_ date: Date) {
        start = Self.calendar.startOfDay(for: date)
    }

    mutating func changeEnd(_ date: Date) {
        end = Self.calendar.startOfDay(for: date)
    }
}

public struct FiveFormDateRangeSelector: View {
    @Environment(\.locale) private var locale
    @Binding private var range: FiveFormDateRange
    private let startLabel: String
    private let endLabel: String
    private let error: String?

    public init(
        range: Binding<FiveFormDateRange>,
        startLabel: String,
        endLabel: String,
        error: String? = nil
    ) {
        _range = range
        self.startLabel = startLabel
        self.endLabel = endLabel
        self.error = error
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            VStack(spacing: CGFloat.five.space16) {
                dateField(startLabel, selection: Binding(
                    get: { range.start },
                    set: { range.changeStart($0) }
                ))
                Divider()
                    .overlay(Color.five.hairline)
                dateField(endLabel, selection: Binding(
                    get: { range.end },
                    set: { range.changeEnd($0) }
                ))
            }
            .padding(CGFloat.five.space16)
            .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
            .overlay {
                FiveRadius.continuous(FiveRadius.row)
                    .strokeBorder(error == nil ? Color.five.hairline : Color.five.destructive, lineWidth: 1)
            }
            if let error {
                FiveFormFeedback(error, kind: .validation)
            }
        }
    }

    private func dateField(_ label: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            DatePicker(label, selection: selection, displayedComponents: .date)
                .labelsHidden()
            #if os(iOS)
                .datePickerStyle(.compact)
            #endif
                .environment(\.locale, FiveLocale.westernDigits(for: locale))
                .environment(\.calendar, FiveFormDateRange.calendar)
                .environment(\.timeZone, FiveFormDateRange.calendar.timeZone)
                .tint(Color.five.ink)
                .frame(minHeight: CGFloat.five.minTapTarget, alignment: .leading)
                .accessibilityLabel(label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
