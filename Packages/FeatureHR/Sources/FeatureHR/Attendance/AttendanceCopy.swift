import CoreNetwork
import DesignSystem
import Foundation

/// Words and formats for the attendance pages. Days and times are the workplace's, never the device's.
struct AttendanceCopy {
    let language: FiveAppLanguage

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "Attendance")
    }

    func day(_ key: String) -> String {
        FiveLocalization.dateOnly(key, language: language) ?? key
    }

    func month(_ month: String) -> String {
        guard let date = WorkplaceTime.noon(of: month + "-01") else { return month }
        let formatter = formatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM y")
        return formatter.string(from: date)
    }

    func time(_ date: Date?) -> String {
        guard let date else { return self("value.none") }
        let formatter = formatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    /// A stored `HH:mm` wall-clock reading, shown the way the language writes times.
    func wallClock(_ text: String) -> String {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, let date = WorkplaceTime.calendar.date(
            from: DateComponents(year: 2000, month: 6, day: 1, hour: parts[0], minute: parts[1])
        ) else { return text }
        return time(date)
    }

    func number(_ value: Int) -> String {
        FiveLocale.formatInteger(value, locale: language.locale)
    }

    func loadedPeople(shown: Int, total: Int) -> String {
        String(format: self("template.loadedPeople"), arguments: [number(shown), number(total)])
    }

    func duration(minutes: Int?) -> String {
        guard let minutes else { return self("value.none") }
        return self("duration")
            .replacingOccurrences(of: "%h", with: number(minutes / 60))
            .replacingOccurrences(of: "%m", with: number(minutes % 60))
    }

    func state(_ state: AttendanceState) -> String {
        switch state {
        case .present: self("state.present")
        case .late: self("state.late")
        case .absent: self("state.absent")
        case .leave: self("state.leave")
        case .notStarted: self("state.notStarted")
        case .weekend: self("state.weekend")
        case .holiday: self("state.holiday")
        case .other: self("state.other")
        }
    }

    func state(_ state: TeamDayState) -> String {
        self("team.state.\(state.rawValue)")
    }

    func kind(_ kind: PunchKind?) -> String {
        switch kind {
        case .checkIn: self("kind.in")
        case .checkOut: self("kind.out")
        case nil: self("kind.other")
        }
    }

    private func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = FiveLocale.westernDigits(for: language.locale)
        formatter.calendar = WorkplaceTime.calendar
        formatter.timeZone = WorkplaceTime.zone
        return formatter
    }
}
