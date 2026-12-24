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
        formatter.setLocalizedDateFormatFromTemplate("yMMMMd")
        return formatter.string(from: date)
    }

    mutating func changeStart(_ date: Date) {
        start = Self.calendar.startOfDay(for: date)
    }

    mutating func changeEnd(_ date: Date) {
        end = Self.calendar.startOfDay(for: date)
    }

    static func feedback(from previous: Self, to current: Self) -> FiveFormDateCommitFeedback {
        guard previous != current else { return .none }
        if current.isChronological {
            return .selection
        }
        return previous.isChronological ? .warning : .none
    }
}

enum FiveFormDateCommitFeedback: Equatable {
    case none
    case selection
    case warning
}

public struct FiveFormDateRangeSelector: View {
    private enum Endpoint: String, Identifiable {
        case start
        case end

        var id: Self {
            self
        }
    }

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing: Endpoint?
    @State private var acceptedChanges = 0
    @State private var rangeWarnings = 0
    @State private var announcesInvalidRange = false
    @Binding private var range: FiveFormDateRange
    private let startLabel: String
    private let endLabel: String
    private let error: String?
    private let accessibilityPrefix: String
    private let onBeginEditing: () -> Void

    public init(
        range: Binding<FiveFormDateRange>,
        startLabel: String,
        endLabel: String,
        error: String? = nil,
        accessibilityPrefix: String = "five.form.date",
        onBeginEditing: @escaping () -> Void = {}
    ) {
        _range = range
        self.startLabel = startLabel
        self.endLabel = endLabel
        self.error = error
        self.accessibilityPrefix = accessibilityPrefix
        self.onBeginEditing = onBeginEditing
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            VStack(spacing: 0) {
                dateRow(startLabel, date: range.start, endpoint: .start)
                Divider()
                    .overlay(Color.five.hairline)
                    .padding(.horizontal, CGFloat.five.space16)
                dateRow(endLabel, date: range.end, endpoint: .end)
            }
            .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
            .overlay {
                FiveRadius.continuous(FiveRadius.row)
                    .strokeBorder(error == nil ? Color.five.inkSecondary : Color.five.destructive, lineWidth: 1)
            }
            if let error {
                FiveFormFeedback(error, kind: .validation)
            }
        }
        .sheet(item: $editing, onDismiss: announceValidation) { endpoint in
            FiveFormDateEditor(
                title: endpoint == .start ? startLabel : endLabel,
                initialDate: endpoint == .start ? range.start : range.end,
                locale: locale
            ) { date in
                commit(date, endpoint: endpoint)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sensoryFeedback(.selection, trigger: acceptedChanges)
        .sensoryFeedback(.warning, trigger: rangeWarnings)
    }

    private func commit(_ date: Date, endpoint: Endpoint) {
        let previous = range
        switch endpoint {
        case .start: range.changeStart(date)
        case .end: range.changeEnd(date)
        }
        switch FiveFormDateRange.feedback(from: previous, to: range) {
        case .selection:
            acceptedChanges += 1
        case .warning:
            rangeWarnings += 1
            announcesInvalidRange = true
        case .none:
            break
        }
    }

    private func announceValidation() {
        guard announcesInvalidRange else { return }
        announcesInvalidRange = false
        guard !range.isChronological else { return }
        let fallback = FiveTypography.isArabic(locale)
            ? "يجب ألا يسبق تاريخ النهاية تاريخ البداية."
            : "End date must not be before start date."
        AccessibilityNotification.Announcement(error ?? fallback).post()
    }

    private func dateRow(_ label: String, date: Date, endpoint: Endpoint) -> some View {
        let formatted = FiveFormDateRange.display(date, locale: locale)
        return Button {
            onBeginEditing()
            editing = endpoint
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                if dynamicTypeSize.isAccessibilitySize {
                    fieldLabel(label)
                    dateValue(formatted)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: CGFloat.five.space12) {
                            fieldLabel(label).fixedSize()
                            Spacer(minLength: CGFloat.five.space8)
                            dateValue(formatted).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                            fieldLabel(label)
                            dateValue(formatted)
                        }
                    }
                }
            }
            .padding(.horizontal, CGFloat.five.space16)
            .padding(.vertical, CGFloat.five.space12)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.rowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(FivePressStyle())
        .accessibilityLabel(label)
        .accessibilityValue(formatted)
        .accessibilityIdentifier("\(accessibilityPrefix)-\(endpoint.rawValue)")
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
    }

    private func dateValue(_ formatted: String) -> some View {
        HStack(spacing: CGFloat.five.space8) {
            Text(formatted)
                .font(Font.five.numbers(Font.five.rowTitle))
                .foregroundStyle(Color.five.ink)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: formatted)
            FiveSymbolImage(name: "calendar")
                .foregroundStyle(Color.five.moduleAccentLeave)
        }
    }
}

private struct FiveFormDateEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    private let title: String
    private let locale: Locale
    private let onDone: (Date) -> Void

    init(title: String, initialDate: Date, locale: Locale, onDone: @escaping (Date) -> Void) {
        self.title = title
        _date = State(initialValue: initialDate)
        self.locale = locale
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    selectedDate
                    DatePicker(title, selection: $date, displayedComponents: .date)
                        .labelsHidden()
                    #if os(iOS)
                        .datePickerStyle(.graphical)
                    #endif
                        .environment(\.locale, FiveLocale.westernDigits(for: locale))
                        .environment(\.calendar, FiveFormDateRange.calendar)
                        .environment(\.timeZone, FiveFormDateRange.calendar.timeZone)
                        .tint(Color.five.ink)
                        .accessibilityLabel(title)
                        .accessibilityIdentifier("journey-date-picker")
                }
                .frame(maxWidth: CGFloat.five.iPadContentMaxWidth)
                .padding(CGFloat.five.space16)
                .frame(maxWidth: .infinity)
            }
            .background(Color.five.canvas)
            .navigationTitle(Text(title))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(arabic ? "إلغاء" : "Cancel") {
                            dismiss()
                        }
                        .accessibilityIdentifier("journey-date-cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(arabic ? "تم" : "Done") {
                            onDone(date)
                            dismiss()
                        }
                        .accessibilityIdentifier("journey-date-done")
                    }
                }
        }
        .environment(\.locale, FiveLocale.westernDigits(for: locale))
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .tint(Color.five.ink)
    }

    private var selectedDate: some View {
        HStack(spacing: CGFloat.five.space12) {
            FiveSymbolImage(name: "calendar")
                .font(Font.five.title3)
                .foregroundStyle(Color.five.moduleAccentLeave)
                .frame(width: CGFloat.five.minTapTarget, height: CGFloat.five.minTapTarget)
                .background(Color.five.grouped, in: FiveRadius.continuous(FiveRadius.chip))
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(arabic ? "التاريخ المحدد" : "Selected date")
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(FiveFormDateRange.display(date, locale: locale))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("journey-date-selection")
    }

    private var arabic: Bool {
        FiveTypography.isArabic(locale)
    }
}
