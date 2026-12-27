import CoreAuth
import Foundation

/// The company's working days and clock. The server keeps both in this zone, so the device zone
/// never moves a day or a time.
public enum WorkplaceTime {
    public static let zone = TimeZone(identifier: "Africa/Cairo") ?? .gmt

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// The `yyyy-MM-dd` key of the workplace day that holds this instant.
    public static func day(of date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Noon of a day key, so that adding days never crosses a clock change.
    public static func noon(of day: String) -> Date? {
        guard ServerDate.isDay(day) else { return nil }
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// The `yyyy-MM` key `months` away.
    public static func month(_ month: String, adding months: Int) -> String? {
        noon(of: month + "-15")
            .flatMap { calendar.date(byAdding: .month, value: months, to: $0) }
            .map { String(day(of: $0).prefix(7)) }
    }

    public static func day(_ day: String, adding days: Int) -> String? {
        noon(of: day).flatMap { calendar.date(byAdding: .day, value: days, to: $0) }.map(self.day(of:))
    }

    /// The 24-hour `HH:mm` wall-clock reading at the workplace.
    public static func clock(of date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

public enum PunchKind: String, Sendable, CaseIterable, Hashable {
    case checkIn = "in"
    case checkOut = "out"
}

public struct AttendanceCorrection: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable {
        case pending, approved, rejected
    }

    public let id: UUID
    public let kind: PunchKind
    public let day: String
    /// Wall-clock time at the workplace, `HH:mm`.
    public let time: String
    public let status: Status
    public let reason: String
    /// What HR asked and still waits for.
    public let question: String?
    /// HR's latest request for proof, and what arrived for it.
    public let evidence: EvidenceRequest?
    public let decisionNote: String?
    public let createdAt: Date
}

public struct CorrectionRequest: Sendable, Equatable {
    public let day: String
    public let kind: PunchKind
    public let time: String
    public let reason: String

    public init(day: String, kind: PunchKind, time: String, reason: String) {
        self.day = day
        self.kind = kind
        self.time = time
        self.reason = reason
    }
}

public struct CorrectionReceipt: Sendable, Equatable {
    public let id: UUID
}

public enum AttendanceState: Sendable, Equatable, Hashable {
    case present, late, absent, leave, notStarted, weekend, holiday
    case other(String)

    init(_ text: String) {
        switch text.lowercased() {
        case "present": self = .present
        case "late": self = .late
        case "absent": self = .absent
        case "leave", "on_leave": self = .leave
        case "not_started", "notstarted": self = .notStarted
        case "weekend": self = .weekend
        case "holiday": self = .holiday
        default: self = .other(text)
        }
    }
}

public struct AttendanceDay: Sendable, Equatable, Identifiable {
    public let day: String
    public let state: AttendanceState
    public let checkInAt: Date?
    public let checkOutAt: Date?
    public let workedMinutes: Int?
    public let placeName: String?

    public var id: String {
        day
    }
}

public struct AttendanceMonth: Sendable, Equatable {
    public let month: String
    public let present: Int
    public let late: Int
    public let absent: Int
    public let leave: Int
    public let totalMinutes: Int
    public let days: [AttendanceDay]
}

public struct AttendanceEvent: Sendable, Equatable, Identifiable {
    public let id: String
    /// Nil for a kind this version does not know.
    public let kind: PunchKind?
    public let recordedAt: Date
    public let placeName: String?
}

public struct AttendanceDayDetail: Sendable, Equatable {
    public let day: AttendanceDay
    public let events: [AttendanceEvent]
    public let correctionPending: Bool
}

enum AttendanceWire {
    static func id(_ text: String) throws -> UUID {
        guard let value = UUID(uuidString: text) else { throw APIProblem(.unreachable) }
        return value
    }

    static func day(_ text: String) throws -> String {
        guard ServerDate.isDay(text) else { throw APIProblem(.unreachable) }
        return text
    }

    static func instant(_ text: String) throws -> Date {
        guard let value = ServerDate.instant(text) else { throw APIProblem(.unreachable) }
        return value
    }

    static func instant(ifPresent text: String?) throws -> Date? {
        try text.map { try instant($0) }
    }
}

public extension LiveAPI {
    func myCorrections(_ scope: SessionScope) async -> Result<[AttendanceCorrection], APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceCorrectionsMe().ok.body.json.data
            let rows = try data.items.map { item in
                guard let kind = PunchKind(rawValue: item.kind.rawValue),
                      let status = AttendanceCorrection.Status(rawValue: item.status.rawValue)
                else { throw APIProblem(.unreachable) }
                return try AttendanceCorrection(
                    id: AttendanceWire.id(item.id), kind: kind, day: AttendanceWire.day(item.date),
                    time: item.time, status: status, reason: item.reason, question: item.question,
                    evidence: item.evidenceRequest.map {
                        try EvidenceRequest(
                            status: $0.status.rawValue, note: $0.note, proof: $0.proof.map(\.rawValue),
                            received: $0.received.map(\.rawValue), askedAt: $0.askedAt, answeredAt: $0.answeredAt
                        )
                    },
                    decisionNote: item.decisionNote, createdAt: AttendanceWire.instant(item.createdAt)
                )
            }
            guard Set(rows.map(\.id)).count == rows.count else { throw APIProblem(.unreachable) }
            return rows
        }
    }

    func requestCorrection(
        _ scope: SessionScope, key: UUID, _ request: CorrectionRequest
    ) async -> Result<CorrectionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            guard let kind = Components.Schemas.CreateAttendanceCorrectionRequest.kindPayload(
                rawValue: request.kind.rawValue
            ) else { throw APIProblem(.invalid) }
            let data = try await client.createAttendanceCorrection(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(date: request.day, kind: kind, time: request.time, reason: request.reason))
            ).ok.body.json.data
            return try CorrectionReceipt(id: AttendanceWire.id(data.id))
        }
    }

    func myAttendance(_ scope: SessionScope, month: String) async -> Result<AttendanceMonth, APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceMe(query: .init(month: month)).ok.body.json.data
            guard data.month == month else { throw APIProblem(.unreachable) }
            let days = try data.days.map { item in
                try AttendanceDay(
                    day: AttendanceWire.day(item.date), state: AttendanceState(item.status),
                    checkInAt: AttendanceWire.instant(ifPresent: item.checkInAt),
                    checkOutAt: AttendanceWire.instant(ifPresent: item.checkOutAt),
                    workedMinutes: item.workedMinutes, placeName: item.placeName
                )
            }
            let summary = data.summary
            let counts = [summary.present, summary.late, summary.absent, summary.leave, summary.totalMinutes]
            guard days.allSatisfy({ $0.day.hasPrefix(month + "-") }), Set(days.map(\.day)).count == days.count,
                  counts.allSatisfy({ $0 >= 0 }), days.allSatisfy({ ($0.workedMinutes ?? 0) >= 0 })
            else { throw APIProblem(.unreachable) }
            return AttendanceMonth(
                month: data.month, present: data.summary.present, late: data.summary.late,
                absent: data.summary.absent, leave: data.summary.leave,
                totalMinutes: data.summary.totalMinutes, days: days
            )
        }
    }

    func myAttendanceDay(_ scope: SessionScope, day: String) async -> Result<AttendanceDayDetail, APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceMeDay(query: .init(date: day)).ok.body.json.data
            guard data.date == day else { throw APIProblem(.unreachable) }
            let summary = try AttendanceDay(
                day: day, state: AttendanceState(data.status),
                checkInAt: AttendanceWire.instant(ifPresent: data.checkInAt),
                checkOutAt: AttendanceWire.instant(ifPresent: data.checkOutAt),
                workedMinutes: data.workedMinutes, placeName: nil
            )
            let events = try data.events.map { item in
                try AttendanceEvent(
                    id: item.id, kind: PunchKind(rawValue: item.kind),
                    recordedAt: AttendanceWire.instant(item.recordedAt), placeName: item.placeName
                )
            }
            guard Set(events.map(\.id)).count == events.count, events.allSatisfy({ !$0.id.isEmpty }),
                  (summary.workedMinutes ?? 0) >= 0 else { throw APIProblem(.unreachable) }
            return AttendanceDayDetail(day: summary, events: events, correctionPending: data.correctionPending)
        }
    }
}
