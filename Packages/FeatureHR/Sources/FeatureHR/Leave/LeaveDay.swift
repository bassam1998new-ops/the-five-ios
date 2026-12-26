import CoreNetwork
import Foundation

/// A calendar day with no time and no time zone. Dates for the pickers sit at noon UTC and the pickers
/// use the same UTC calendar, so a day never moves when the device is somewhere else.
public struct LeaveDay: Equatable, Comparable, Hashable, Sendable {
    public let key: String

    public init?(_ key: String) {
        guard ServerDate.isDay(key) else { return nil }
        self.key = key
    }

    public init(_ date: Date) {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: date)
        key = String(format: "%04d-%02d-%02d", parts.year ?? 1, parts.month ?? 1, parts.day ?? 1)
    }

    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// The company's day, which decides what "today" and "this year" mean to the server.
    public static func today(now: Date = Date()) -> LeaveDay {
        var workspace = Calendar(identifier: .gregorian)
        workspace.timeZone = TimeZone(identifier: "Africa/Cairo") ?? .gmt
        let parts = workspace.dateComponents([.year, .month, .day], from: now)
        let noon = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12))
        return LeaveDay(noon ?? now)
    }

    public var date: Date {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        let components = DateComponents(year: parts.first, month: parts.dropFirst().first, day: parts.last, hour: 12)
        return Self.calendar.date(from: components) ?? Date()
    }

    public var year: Int {
        Int(key.prefix(4)) ?? 0
    }

    public func adding(days: Int = 0, months: Int = 0) -> LeaveDay {
        let components = DateComponents(month: months, day: days)
        return LeaveDay(Self.calendar.date(byAdding: components, to: date) ?? date)
    }

    /// The next Monday to Thursday. Weekends differ between companies, and these are outside the usual
    /// ones, so a new request does not open on a day off. The server still counts the working days.
    public var nextLikelyWorkday: LeaveDay {
        let next = adding(days: 1)
        return switch Self.calendar.component(.weekday, from: next.date) {
        case 1: next.adding(days: 1)
        case 6: next.adding(days: 3)
        case 7: next.adding(days: 2)
        default: next
        }
    }

    /// Both ends counted.
    public func span(to end: LeaveDay) -> Int {
        (Self.calendar.dateComponents([.day], from: date, to: end.date).day ?? 0) + 1
    }

    public static func < (lhs: LeaveDay, rhs: LeaveDay) -> Bool {
        lhs.key < rhs.key
    }
}
