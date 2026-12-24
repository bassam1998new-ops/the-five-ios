import CoreNetwork
import DesignSystem
import SwiftUI

struct EmployeeSelfServiceCopy {
    let language: FiveAppLanguage

    func text(_ key: String) -> String {
        FiveLocalization.text(key, language: language)
    }

    var unavailable: String {
        text("employee.read.unavailable")
    }

    func optional(_ value: String?) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return unavailable }
        return value
    }

    func day(_ key: String) -> String {
        FiveLocalization.dateOnly(key, language: language) ?? unavailable
    }

    func month(_ key: String) -> String {
        guard EmployeeDateKey.isMonth(key) else { return unavailable }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.calendar = Calendar(identifier: .gregorian)
        parser.timeZone = .gmt
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: key + "-01") else { return unavailable }
        let formatter = dateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM y")
        return formatter.string(from: date)
    }

    func instant(_ value: Date?) -> String {
        guard let value else { return unavailable }
        let formatter = dateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: value) + " " + text("employee.read.utc")
    }

    func documentDate(_ value: String?) -> String {
        guard let value else { return unavailable }
        return EmployeeDateKey.isDay(value) ? day(value) : instant(EmployeeDateKey.instant(value))
    }

    func number(_ quantity: EmployeeReadQuantity, maximumFractionDigits: Int = 0) -> String {
        guard case let .verified(value) = quantity, value.isFinite else { return unavailable }
        let formatter = NumberFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = maximumFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? unavailable
    }

    func money(_ quantity: EmployeeReadQuantity, currency: String) -> String {
        guard case let .verified(value) = quantity, value.isFinite,
              currency.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil
        else { return unavailable }
        let formatter = NumberFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.numberStyle = .currencyISOCode
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: value)) ?? unavailable
    }

    func attendanceStatus(_ value: String) -> String {
        switch value {
        case "present": text("employee.attendance.present")
        case "late": text("employee.attendance.late")
        case "absent": text("employee.attendance.absent")
        case "leave": text("employee.attendance.leave")
        default: text("employee.read.statusUnavailable")
        }
    }

    func event(_ value: String) -> String {
        switch value {
        case "check_in": text("employee.attendance.checkIn")
        case "check_out": text("employee.attendance.checkOut")
        default: text("employee.read.statusUnavailable")
        }
    }

    func payStatus(_ value: String) -> String {
        switch value {
        case "paid": text("employee.payslips.paid")
        case "released": text("employee.payslips.released")
        default: text("employee.read.statusUnavailable")
        }
    }

    private func dateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        return formatter
    }
}

struct EmployeeReadStatusRow<Value: Equatable & Sendable>: View {
    let state: EmployeeReadState<Value>
    let copy: EmployeeSelfServiceCopy
    let retry: () async -> Void

    var body: some View {
        switch state {
        case .idle, .loading:
            ProgressView(copy.text("common.loading"))
        case .empty:
            Label(copy.text("employee.read.empty"), systemImage: "tray")
                .foregroundStyle(.secondary)
        case .denied:
            Label(copy.text("common.accessDenied"), systemImage: "lock")
        case .unavailable:
            VStack(alignment: .leading, spacing: 12) {
                Label(copy.text("employee.read.recordsUnavailable"), systemImage: "exclamationmark.circle")
                Button(copy.text("common.retry")) { Task { await retry() } }
                    .frame(minHeight: 44, alignment: .leading)
            }
        case .content:
            EmptyView()
        }
    }
}

struct EmployeeReadCoverageRow: View {
    let coverage: EmployeeDataCoverage
    let copy: EmployeeSelfServiceCopy

    var body: some View {
        if coverage == .limited {
            Label(copy.text("employee.read.limited"), systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Both labels wrap independently at large Dynamic Type and in Arabic.
struct EmployeeReadField: View {
    let label: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 16)
                Text(value).multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.footnote).foregroundStyle(.secondary)
                Text(value)
            }
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct EmployeeReadPeriodControl: View {
    let label: String
    let previous: String
    let next: String
    let canPrevious: Bool
    let canNext: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack {
            Button(action: onPrevious) {
                Image(systemName: "chevron.backward")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
            .accessibilityLabel(previous)
            .disabled(!canPrevious)
            Spacer(minLength: 4)
            Text(label).font(.headline).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Button(action: onNext) {
                Image(systemName: "chevron.forward")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
            .accessibilityLabel(next)
            .disabled(!canNext)
        }
        .buttonStyle(.borderless)
    }
}

enum EmployeeReadPeriods {
    static func calendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    static func current(_ unit: Calendar.Component) -> String {
        key(Date(), unit: unit)
    }

    static func step(_ value: String, unit: Calendar.Component, by delta: Int) -> String? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar()
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        let full = value + (unit == .year ? "-01-01" : "-01")
        guard EmployeeDateKey.isDay(full), let date = formatter.date(from: full),
              let next = calendar().date(byAdding: unit, value: delta, to: date)
        else { return nil }
        let result = key(next, unit: unit)
        return unit == .year
            ? (EmployeeDateKey.isYear(result) ? result : nil)
            : (EmployeeDateKey.isMonth(result) ? result : nil)
    }

    private static func key(_ date: Date, unit: Calendar.Component) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar()
        formatter.timeZone = .gmt
        formatter.dateFormat = unit == .year ? "yyyy" : "yyyy-MM"
        return formatter.string(from: date)
    }
}

extension View {
    func employeeReadPresentation(language: FiveAppLanguage) -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
            .environment(\.locale, language.locale)
            .environment(\.layoutDirection, language.layoutDirection)
        #else
        listStyle(.inset)
            .environment(\.locale, language.locale)
            .environment(\.layoutDirection, language.layoutDirection)
        #endif
    }
}
