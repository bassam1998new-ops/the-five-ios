import CoreAuth
import Foundation

extension LiveAPI {
    /// For a change the page never sends again by itself: every call is a new action with its own key.
    /// After a lost answer the caller must look before sending again.
    func writeOnce<Value: Sendable>(
        _ scope: SessionScope, _ operation: (Client, String) async throws -> Value
    ) async -> Result<Value, APIProblem> {
        await write(scope, key: UUID(), operation)
    }
}

enum WorkToolsWire {
    static func day(ifPresent text: String?) throws -> String? {
        try text.map { try AttendanceWire.day($0) }
    }

    /// Wall-clock time as `HH:mm`; seconds are not shown.
    static func clock(ifPresent text: String?) throws -> String? {
        guard let text else { return nil }
        guard text.range(of: #"^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$"#, options: .regularExpression) != nil
        else { throw APIProblem(.unreachable) }
        return String(text.prefix(5))
    }

    /// Text the person may not have filled in. Blank counts as missing.
    static func text(_ value: String?) -> String? {
        value.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }
}

public extension WorkplaceTime {
    /// The zone a record names, or the workplace zone when it names none this device knows.
    static func zone(named identifier: String?) -> TimeZone {
        identifier.flatMap(TimeZone.init(identifier:)) ?? zone
    }

    static func calendar(in zone: TimeZone) -> Calendar {
        var calendar = Self.calendar
        calendar.timeZone = zone
        return calendar
    }

    static func day(of date: Date, in zone: TimeZone) -> String {
        let parts = calendar(in: zone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func clock(of date: Date, in zone: TimeZone) -> String {
        let parts = calendar(in: zone).dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The instant of a wall-clock reading. Nil when the clock skipped that time.
    static func instant(day: String, clock: String, in zone: TimeZone = WorkplaceTime.zone) -> Date? {
        let date = day.split(separator: "-").compactMap { Int($0) }
        let time = clock.split(separator: ":").compactMap { Int($0) }
        guard ServerDate.isDay(day), date.count == 3, time.count == 2,
              let instant = calendar(in: zone).date(from: DateComponents(
                  year: date[0], month: date[1], day: date[2], hour: time[0], minute: time[1]
              )),
              self.clock(of: instant, in: zone) == clock, self.day(of: instant, in: zone) == day
        else { return nil }
        return instant
    }
}
