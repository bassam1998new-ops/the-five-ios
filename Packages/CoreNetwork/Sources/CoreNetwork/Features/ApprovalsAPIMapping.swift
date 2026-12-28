import Foundation

/// A malformed value fails the whole read, so it never shows as empty, zero or a guess.
private enum ApprovalValue {
    static func id(_ text: String) throws -> UUID {
        guard let id = UUID(uuidString: text) else { throw APIProblem(.unreachable) }
        return id
    }

    static func day(_ text: String) throws -> String {
        let style = Date.ISO8601FormatStyle().year().month().day()
        guard text.count == 10, let date = try? style.parse(text), style.format(date) == text else {
            throw APIProblem(.unreachable)
        }
        return text
    }

    static func time(_ text: String) throws -> String {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard text.utf8.count == 5, parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0 ... 23).contains(hour), (0 ... 59).contains(minute)
        else { throw APIProblem(.unreachable) }
        return text
    }

    static func instant(_ text: String) throws -> Date {
        for fraction in [true, false] {
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: fraction).parse(text) {
                return date
            }
        }
        throw APIProblem(.unreachable)
    }

    static func days(_ value: Double) throws -> Decimal {
        guard value.isFinite, value >= 0, let days = Decimal(string: String(value)) else {
            throw APIProblem(.unreachable)
        }
        return days
    }

    static func optional(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

extension ApprovalItem {
    init(_ item: Components.Schemas.ApprovalsListResponse.dataPayload.itemsPayloadPayload) throws {
        switch item {
        case let .case1(value): self = try .leave(TeamLeaveRequest(value.request))
        case let .case2(value): self = try .correction(WaitingCorrection(value.request))
        }
    }
}

extension TeamLeaveRequest {
    typealias InboxLeave = Components.Schemas.ApprovalsListResponse.dataPayload.itemsPayloadPayload
        .Case1Payload.requestPayload

    init(_ row: InboxLeave) throws {
        try self.init(
            id: row.id, employeeName: row.employeeName, leaveTypeName: row.leaveTypeName,
            startDate: row.startDate, endDate: row.endDate, workdays: row.workdays, status: row.status.rawValue,
            reason: row.reason, decisionNote: row.decisionNote, createdAt: row.createdAt, canDecide: row.canDecide,
            canUndo: row.canUndo,
            messages: row.messages.map {
                try LeaveMessage(kind: $0.kind.rawValue, text: $0.text, sentAt: $0.createdAt)
            }
        )
    }

    init(_ row: Components.Schemas.LeaveRequestsResponse.dataPayload.itemsPayloadPayload) throws {
        try self.init(
            id: row.id, employeeName: row.employeeName, leaveTypeName: row.leaveTypeName,
            startDate: row.startDate, endDate: row.endDate, workdays: row.workdays, status: row.status.rawValue,
            reason: row.reason, decisionNote: row.decisionNote, createdAt: row.createdAt, canDecide: row.canDecide,
            canUndo: row.canUndo,
            messages: row.messages.map {
                try LeaveMessage(kind: $0.kind.rawValue, text: $0.text, sentAt: $0.createdAt)
            }
        )
    }

    private init(
        id: String, employeeName: String?, leaveTypeName: String?, startDate: String, endDate: String,
        workdays: Double, status: String, reason: String?, decisionNote: String?, createdAt: String, canDecide: Bool,
        canUndo: Bool, messages: [LeaveMessage]
    ) throws {
        guard let status = Status(rawValue: status) else { throw APIProblem(.unreachable) }
        let start = try ApprovalValue.day(startDate)
        let end = try ApprovalValue.day(endDate)
        guard start <= end else { throw APIProblem(.unreachable) }
        try self.init(
            id: ApprovalValue.id(id),
            employeeName: ApprovalValue.optional(employeeName),
            leaveTypeName: ApprovalValue.optional(leaveTypeName),
            startDate: start,
            endDate: end,
            workdays: ApprovalValue.days(workdays),
            status: status,
            reason: ApprovalValue.optional(reason),
            decisionNote: ApprovalValue.optional(decisionNote),
            createdAt: ApprovalValue.instant(createdAt),
            canDecide: canDecide && status == .pending,
            canUndo: canUndo && status == .approved,
            messages: messages
        )
    }
}

extension WaitingCorrection {
    typealias InboxRow = Components.Schemas.ApprovalsListResponse.dataPayload.itemsPayloadPayload.Case2Payload
        .requestPayload

    init(_ row: InboxRow) throws {
        guard let punch = Punch(rawValue: row.kind.rawValue), let name = ApprovalValue.optional(row.employeeName)
        else { throw APIProblem(.unreachable) }
        try self.init(
            id: ApprovalValue.id(row.id),
            employeeName: name,
            punch: punch,
            date: ApprovalValue.day(row.date),
            time: ApprovalValue.time(row.time),
            reason: row.reason,
            question: ApprovalValue.optional(row.question),
            evidence: row.evidenceRequest.map {
                try EvidenceRequest(
                    status: $0.status.rawValue, note: $0.note, proof: $0.proof.map(\.rawValue),
                    received: $0.received.map(\.rawValue), askedAt: $0.askedAt, answeredAt: $0.answeredAt
                )
            },
            needsWitness: row.needsWitness,
            createdAt: ApprovalValue.instant(row.createdAt)
        )
    }
}

extension DecisionReceipt {
    /// For a route that answers only with the record's id.
    init(id: String, verdict: ApprovalVerdict, expecting: UUID) throws {
        guard try ApprovalValue.id(id) == expecting else { throw APIProblem(.unreachable) }
        self.init(id: expecting, verdict: verdict, payrollRevisionPeriods: [])
    }

    /// A receipt for another record or the other outcome is not a confirmation of this decision.
    init(id: String, status: String, periods: [String], expecting: (id: UUID, verdict: ApprovalVerdict)) throws {
        let expected = expecting.verdict == .approve ? "approved" : "rejected"
        guard try ApprovalValue.id(id) == expecting.id, status == expected else { throw APIProblem(.unreachable) }
        for period in periods {
            _ = try ApprovalValue.day(period + "-01")
        }
        self.init(id: expecting.id, verdict: expecting.verdict, payrollRevisionPeriods: periods)
    }
}
