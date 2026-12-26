import CoreAuth
import Foundation

/// Editing a shared shift, not assigning another person to it. Times and days follow the workplace.
public struct ShiftTemplateHours: Sendable, Equatable, Identifiable {
    public let day: Int
    public var id: Int { day }
    public var start: String
    public var end: String

    public init(day: Int, start: String, end: String) {
        self.day = day
        self.start = start
        self.end = end
    }
}

public struct ShiftTemplateEdit: Sendable, Equatable {
    public var name: String
    public var start: String
    public var end: String
    public var workdays: [Int]
    public var placeID: UUID?
    public var hasBreak: Bool
    public var weekdayHours: [ShiftTemplateHours]
    /// Nil asks the existing server rule to calculate the default, rather than leaving the field unchanged.
    public var paidHours: Double?
    public var overtimeAfterHours: Double?

    public init(
        name: String, start: String, end: String, workdays: [Int], placeID: UUID?, hasBreak: Bool,
        weekdayHours: [ShiftTemplateHours], paidHours: Double?, overtimeAfterHours: Double?
    ) {
        self.name = name
        self.start = start
        self.end = end
        self.workdays = workdays.sorted()
        self.placeID = placeID
        self.hasBreak = hasBreak
        self.weekdayHours = weekdayHours.sorted { $0.day < $1.day }
        self.paidHours = paidHours
        self.overtimeAfterHours = overtimeAfterHours
    }

    public var isValid: Bool {
        (1 ... 80).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count)
            && Self.validSpan(start, end)
            && !workdays.isEmpty && Self.validDays(workdays)
            && Set(weekdayHours.map(\.day)).count == weekdayHours.count
            && weekdayHours.allSatisfy { workdays.contains($0.day) && Self.validSpan($0.start, $0.end) }
            && [paidHours, overtimeAfterHours].allSatisfy { value in value.map { (0.5 ... 24).contains($0) } ?? true }
    }

    private static func validSpan(_ start: String, _ end: String) -> Bool {
        func minutes(_ clock: String) -> Int? {
            guard clock.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil else {
                return nil
            }
            let parts = clock.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 ? parts[0] * 60 + parts[1] : nil
        }
        guard let start = minutes(start), let end = minutes(end) else { return false }
        return (end - start + 1440) % 1440 >= 30
    }

    static func validDays(_ days: [Int]) -> Bool {
        Set(days).count == days.count && days.allSatisfy { (0 ... 6).contains($0) }
    }

    fileprivate var nullFields: Set<String> {
        var fields: Set<String> = []
        if placeID == nil { fields.insert("placeId") }
        if paidHours == nil { fields.insert("paidHours") }
        if overtimeAfterHours == nil { fields.insert("overtimeAfterHours") }
        return fields
    }
}

public struct ShiftTemplatePlace: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let live: Bool
}

public struct ShiftTemplateDetails: Sendable, Equatable {
    public let id: UUID
    public let template: ShiftTemplateEdit
    public let assigned: Int
    public let futureAssigned: Int
    public let places: [ShiftTemplatePlace]
}

public struct ShiftTemplatePerson: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let startsOn: String
    public let endsOn: String?
    public let future: Bool
    public let leaveOverlap: Bool
    public let lockedPayroll: Bool
}

public enum ShiftTemplateFinding: String, Sendable, CaseIterable {
    case target, affected, future, payrollAssignment, override, leaveOverlap, lockedPayroll, oneDayLocked
}

public struct ShiftTemplateImpact: Sendable, Equatable {
    public let counts: [ShiftTemplateFinding: Int]
    public let confirmCount: Int
    public let companyDayLocked: Bool

    public var targetCount: Int { counts[.target] ?? 0 }
    public var affectedCount: Int { counts[.affected] ?? 0 }
}

public enum ShiftTemplateField: String, Sendable, CaseIterable {
    case name, start, end, workdays, placeId, paidHours, overtimeAfterHours, hasBreak, weekdayHours
}

public struct ShiftTemplatePreview: Sendable, Equatable {
    public let shiftID: UUID
    public let edit: ShiftTemplateEdit
    let token: String
    let requestHash: String
    let revision: String
    public let expiresAt: Date
    public let canApply: Bool
    public let reason: String?
    public let nextOffset: Int?
    public let before: ShiftTemplateEdit
    public let after: ShiftTemplateEdit
    public let fields: [ShiftTemplateField]
    public let changedDays: [Int]
    public let impact: ShiftTemplateImpact
    public let people: [ShiftTemplatePerson]

    /// Another page belongs to the same exact reviewed operation, not merely the same shift.
    public func appending(_ page: ShiftTemplatePreview) -> ShiftTemplatePreview? {
        guard nextOffset == people.count, page.shiftID == shiftID, page.edit == edit, page.token == token,
              page.requestHash == requestHash, page.revision == revision, page.expiresAt == expiresAt,
              page.before == before, page.after == after, page.fields == fields, page.changedDays == changedDays,
              page.impact == impact, page.canApply == canApply, page.reason == reason,
              Set(people.map(\.id)).isDisjoint(with: page.people.map(\.id)), !page.people.isEmpty
        else { return nil }
        return ShiftTemplatePreview(
            shiftID: shiftID, edit: edit, token: token, requestHash: requestHash, revision: revision,
            expiresAt: expiresAt, canApply: canApply, reason: reason, nextOffset: page.nextOffset,
            before: before, after: after, fields: fields, changedDays: changedDays, impact: impact,
            people: people + page.people
        )
    }

    public func confirmation(reviewed: Bool, now: Date = Date()) -> ShiftTemplateConfirmation? {
        guard canApply, expiresAt > now, impact.confirmCount == 0 || reviewed else { return nil }
        return ShiftTemplateConfirmation(
            shiftID: shiftID, edit: edit, token: token, requestHash: requestHash,
            confirmCount: impact.confirmCount, targetCount: impact.targetCount, affectedCount: impact.affectedCount
        )
    }
}

public struct ShiftTemplateConfirmation: Sendable, Equatable {
    public let shiftID: UUID
    public let edit: ShiftTemplateEdit
    let token: String
    let requestHash: String
    let confirmCount: Int
    let targetCount: Int
    let affectedCount: Int
}

public struct ShiftTemplateReceipt: Sendable, Equatable {
    public let shiftID: UUID
    public let operationID: UUID
    public let targetCount: Int
    public let affectedCount: Int
    public let startsOn: String
    public let committedAt: Date
}

public extension LiveAPI {
    func shiftTemplate(_ scope: SessionScope, shift: UUID) async -> Result<ShiftTemplateDetails, APIProblem> {
        await read(scope) { client in
            let value = try await client.getAttendanceShiftsIdTemplate(path: .init(id: shift.uuidString.lowercased()))
                .ok.body.json.data
            let facts = value.template
            let edit = try ShiftTemplateWire.facts(ShiftTemplateEdit(
                name: facts.name, start: facts.start, end: facts.end, workdays: facts.workdays,
                placeID: facts.placeId.map { try AttendanceWire.id($0) }, hasBreak: facts.hasBreak,
                weekdayHours: facts.weekdayHours.map { .init(day: $0.day, start: $0.start, end: $0.end) },
                paidHours: facts.paidHours, overtimeAfterHours: facts.overtimeAfterHours
            ))
            let places = try value.places.map { row in
                try ShiftTemplatePlace(id: AttendanceWire.id(row.placeId), name: row.name, live: row.live)
            }
            guard try AttendanceWire.id(value.shiftId) == shift, value.assigned >= 0, value.futureAssigned >= 0,
                  Set(places.map(\.id)).count == places.count
            else { throw APIProblem(.unreachable) }
            return ShiftTemplateDetails(id: shift, template: edit, assigned: value.assigned,
                                        futureAssigned: value.futureAssigned, places: places)
        }
    }

    func previewShiftTemplate(
        _ scope: SessionScope, shift: UUID, edit: ShiftTemplateEdit, after page: ShiftTemplatePreview? = nil
    ) async -> Result<ShiftTemplatePreview, APIProblem> {
        guard edit.isValid, page == nil || (page?.shiftID == shift && page?.edit == edit && page?.nextOffset != nil)
        else { return .failure(.init(.invalid)) }
        let offset = page?.nextOffset ?? 0
        return await read(scope) { client in
            let value = try await ExplicitNull.sending(page == nil ? ["previousToken"] : [],
                                                       objectFields: ["edit": edit.nullFields])
            {
                try await client.postAttendanceShiftsIdTemplatepreview(
                    path: .init(id: shift.uuidString.lowercased()),
                    body: .json(.init(edit: .init(
                        name: edit.name, start: edit.start, end: edit.end, workdays: edit.workdays,
                        placeId: edit.placeID?.uuidString.lowercased(), hasBreak: edit.hasBreak,
                        weekdayHours: edit.weekdayHours.map { .init(day: $0.day, start: $0.start, end: $0.end) },
                        paidHours: edit.paidHours, overtimeAfterHours: edit.overtimeAfterHours
                    ), offset: offset, previousToken: page?.token))
                ).ok.body.json.data
            }
            return try ShiftTemplateWire.preview(value, shift: shift, edit: edit, offset: offset)
        }
    }

    func applyShiftTemplate(
        _ scope: SessionScope, key: UUID, _ confirmation: ShiftTemplateConfirmation
    ) async -> Result<ShiftTemplateReceipt, APIProblem> {
        let edit = confirmation.edit
        let result: Result<ShiftTemplateReceipt, APIProblem> = await write(scope, key: key) { client, header in
            let answer = try await ExplicitNull.sending([], objectFields: ["edit": edit.nullFields]) {
                try await client.postAttendanceShiftsIdTemplate(
                    path: .init(id: confirmation.shiftID.uuidString.lowercased()),
                    headers: .init(Idempotency_hyphen_Key: header), body: .json(.init(edit: .init(
                            name: edit.name, start: edit.start, end: edit.end, workdays: edit.workdays,
                            placeId: edit.placeID?.uuidString.lowercased(), hasBreak: edit.hasBreak,
                            weekdayHours: edit.weekdayHours.map { .init(day: $0.day, start: $0.start, end: $0.end) },
                            paidHours: edit.paidHours, overtimeAfterHours: edit.overtimeAfterHours
                        ), requestHash: confirmation.requestHash, token: confirmation.token,
                        confirmCount: confirmation.confirmCount))
                ).ok.body.json.data
            }
            guard try AttendanceWire.id(answer.shiftId) == confirmation.shiftID,
                  try AttendanceWire.id(answer.operationId) == key, answer.requestHash == confirmation.requestHash,
                  answer.version == 4, ShiftTemplateWire.raw(answer.action) == "update",
                  ShiftTemplateWire.raw(answer.outcome) == "committed",
                  answer.targetCount == confirmation.targetCount, answer.affectedCount == confirmation.affectedCount
            else { throw APIProblem(.outcomeUnknown) }
            return try ShiftTemplateReceipt(
                shiftID: confirmation.shiftID, operationID: key, targetCount: answer.targetCount,
                affectedCount: answer.affectedCount, startsOn: AttendanceWire.day(answer.startsOn),
                committedAt: AttendanceWire.instant(answer.committedAt)
            )
        }
        guard await authorization.owns(scope) else { return .failure(.init(.signedOut)) }
        // This operation must have its actual v4 receipt. A partial replay is not proof of that receipt.
        if case let .failure(problem) = result, problem.kind == .savedEarlier {
            return .failure(.init(.outcomeUnknown))
        }
        return result
    }
}

private enum ShiftTemplateWire {
    static func raw(_ value: String) -> String { value }

    static func raw<Value: RawRepresentable>(_ value: Value) -> String where Value.RawValue == String { value.rawValue }

    static func hash(_ text: String) -> Bool {
        text.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil
    }

    typealias PreviewData = Components.Schemas.PostAttendanceShiftsIdTemplatepreviewResponse.dataPayload

    static func facts(_ edit: ShiftTemplateEdit) throws -> ShiftTemplateEdit {
        // Existing facts are not reinterpreted as defaults. Invalid fields prevent editing them.
        guard edit.isValid else { throw APIProblem(.unreachable) }
        return edit
    }

    static func preview(
        _ value: PreviewData, shift: UUID, edit: ShiftTemplateEdit, offset: Int
    ) throws -> ShiftTemplatePreview {
        let before = value.before, after = value.after
        let beforeEdit = try facts(ShiftTemplateEdit(
            name: before.name, start: before.start, end: before.end, workdays: before.workdays,
            placeID: before.placeId.map { try AttendanceWire.id($0) }, hasBreak: before.hasBreak,
            weekdayHours: before.weekdayHours.map { .init(day: $0.day, start: $0.start, end: $0.end) },
            paidHours: before.paidHours, overtimeAfterHours: before.overtimeAfterHours
        ))
        let afterEdit = try facts(ShiftTemplateEdit(
            name: after.name, start: after.start, end: after.end, workdays: after.workdays,
            placeID: after.placeId.map { try AttendanceWire.id($0) }, hasBreak: after.hasBreak,
            weekdayHours: after.weekdayHours.map { .init(day: $0.day, start: $0.start, end: $0.end) },
            paidHours: after.paidHours, overtimeAfterHours: after.overtimeAfterHours
        ))
        let summary = value.summary
        let impact = impact(value)
        let people = try people(value)
        let fields = value.fields.compactMap { ShiftTemplateField(rawValue: raw($0)) }
        guard try AttendanceWire.id(value.shiftId) == shift,
              ShiftTemplateWire.hash(value.requestHash), ShiftTemplateWire.hash(value.revision),
              value.token.range(of: "^[0-9]{1,12}\\.[0-9a-f]{64}$", options: .regularExpression) != nil,
              value.canApply == (value.reason == nil), !fields.isEmpty, fields.count == value.fields.count,
              ShiftTemplateEdit.validDays(value.changedDays), impact.counts.values.allSatisfy({ $0 >= 0 }),
              summary.confirmCount >= 0, summary.affectedCount <= summary.targetCount,
              summary.leaveOverlapCount <= summary.targetCount, summary.lockedPayrollCount <= summary.targetCount,
              offset <= summary.targetCount, people.count == min(25, summary.targetCount - offset),
              value.nextOffset == (offset + 25 < summary.targetCount ? offset + 25 : nil),
              Set(people.map(\.id)).count == people.count,
              people.allSatisfy({ row in row.endsOn.map { $0 >= row.startsOn } ?? true })
        else { throw APIProblem(.unreachable) }
        return try ShiftTemplatePreview(
            shiftID: shift, edit: edit, token: value.token, requestHash: value.requestHash,
            revision: value.revision, expiresAt: AttendanceWire.instant(value.expiresAt),
            canApply: value.canApply, reason: value.reason.map { raw($0) }, nextOffset: value.nextOffset,
            before: beforeEdit, after: afterEdit, fields: fields, changedDays: value.changedDays,
            impact: impact, people: people
        )
    }

    private static func impact(_ value: PreviewData) -> ShiftTemplateImpact {
        let summary = value.summary
        let counts: [ShiftTemplateFinding: Int] = [
            .target: summary.targetCount, .affected: summary.affectedCount, .future: summary.futureCount,
            .payrollAssignment: summary.payrollAssignmentCount, .override: summary.overrideCount,
            .leaveOverlap: summary.leaveOverlapCount, .lockedPayroll: summary.lockedPayrollCount,
            .oneDayLocked: summary.oneDayLockedCount,
        ]
        return ShiftTemplateImpact(counts: counts, confirmCount: summary.confirmCount,
                                   companyDayLocked: summary.companyDayLocked)
    }

    private static func people(_ value: PreviewData) throws -> [ShiftTemplatePerson] {
        try value.people.map { row in
            try ShiftTemplatePerson(
                id: AttendanceWire.id(row.employeeId), name: row.name,
                startsOn: AttendanceWire.day(row.startsOn), endsOn: row.endsOn.map { try AttendanceWire.day($0) },
                future: row.future, leaveOverlap: row.leaveOverlap, lockedPayroll: row.lockedPayroll
            )
        }
    }
}
