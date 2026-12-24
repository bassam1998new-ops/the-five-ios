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
    /// The instant of a wall-clock reading. Nil when the clock skipped that time.
    static func instant(day: String, clock: String) -> Date? {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard let noon = noon(of: day), parts.count == 2 else { return nil }
        var fields = calendar.dateComponents([.year, .month, .day], from: noon)
        fields.hour = parts[0]
        fields.minute = parts[1]
        guard let date = calendar.date(from: fields), self.clock(of: date) == clock, self.day(of: date) == day else {
            return nil
        }
        return date
    }
}
