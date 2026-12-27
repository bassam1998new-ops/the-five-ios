import CoreAuth
import Foundation

/// A team member's leave request. `canDecide` is the server's answer for this person and this row.
public struct TeamLeaveRequest: Equatable, Sendable, Identifiable {
    public enum Status: String, CaseIterable, Sendable {
        case pending
        case moreInfo = "more_info"
        case approved
        case rejected
        case cancelled
    }

    public let id: UUID
    public let employeeName: String?
    public let leaveTypeName: String?
    /// Calendar days, `YYYY-MM-DD`.
    public let startDate: String
    public let endDate: String
    public let workdays: Decimal
    public var status: Status
    public let reason: String?
    public let decisionNote: String?
    public let createdAt: Date
    public var canDecide: Bool
    /// The server's answer for this row: its approval can still be taken back.
    public var canUndo: Bool
    /// HR's questions and the employee's replies, oldest first.
    public let messages: [LeaveMessage]
}

/// A request to fix an attendance record that is waiting for HR.
public struct WaitingCorrection: Equatable, Sendable, Identifiable {
    public enum Punch: String, Sendable {
        case checkIn = "in"
        case checkOut = "out"
    }

    public let id: UUID
    public let employeeName: String
    public let punch: Punch
    public let date: String
    /// `HH:MM` on the workplace clock (Cairo).
    public let time: String
    public let reason: String
    /// What HR asked and still waits for.
    public let question: String?
    /// HR's latest request for proof, and what arrived for it.
    public let evidence: EvidenceRequest?
    /// The employee has to show their code to HR in person, so this cannot be approved here.
    public let needsWitness: Bool
    public let createdAt: Date
}

public enum ApprovalItem: Equatable, Sendable, Identifiable {
    case leave(TeamLeaveRequest)
    case correction(WaitingCorrection)
    case details(DetailsRequest)
    case service(ServiceRequest)
    case payslipQuestion(PayslipQuestionSummary)

    public enum Kind: String, CaseIterable, Sendable {
        case leave
        case attendance
        case details
        case service
        case payslipQuestion

        /// The server takes a question back to the employee for these two only.
        public var canAsk: Bool {
            self == .leave || self == .attendance
        }
    }

    // swiftlint:disable:next type_name
    public struct ID: Hashable, Sendable {
        public let kind: Kind
        public let id: UUID

        public init(kind: Kind, id: UUID) {
            self.kind = kind
            self.id = id
        }
    }

    public var id: ID {
        switch self {
        case let .leave(request): ID(kind: .leave, id: request.id)
        case let .correction(request): ID(kind: .attendance, id: request.id)
        case let .details(request): ID(kind: .details, id: request.id)
        case let .service(request): ID(kind: .service, id: request.id)
        case let .payslipQuestion(question): ID(kind: .payslipQuestion, id: question.id)
        }
    }

    public var personName: String? {
        switch self {
        case let .leave(request): request.employeeName
        case let .correction(request): request.employeeName
        case let .details(request): request.employeeName
        case let .service(request): request.employeeName
        case let .payslipQuestion(question): question.employeeName
        }
    }

    public var createdAt: Date {
        switch self {
        case let .leave(request): request.createdAt
        case let .correction(request): request.createdAt
        case let .details(request): request.sentAt
        case let .service(request): request.sentAt
        case let .payslipQuestion(question): question.askedAt
        }
    }

    /// The server only lists a correction to someone who may decide it.
    public var canDecide: Bool {
        switch self {
        case let .leave(request): request.canDecide
        case .correction: true
        case let .details(request): request.canDecide
        case let .service(request): request.canDecide
        // Payroll answers have their own permission and endpoint, never a generic approval.
        case .payslipQuestion: false
        }
    }

    public var needsWitness: Bool {
        if case let .correction(request) = self {
            return request.needsWitness
        }
        return false
    }

    /// The same short number every surface shows, derived from the record's own id.
    public var number: String {
        let head = id.id.uuidString.filter { $0.isLetter || $0.isNumber }.prefix(6).uppercased()
        let prefix = switch id.kind {
        case .leave: "LV-"
        case .payslipQuestion: "PAY-"
        default: "REQ-"
        }
        return prefix + head
    }
}

public enum ApprovalVerdict: String, Sendable {
    case approve
    case reject
}

public struct DecisionReceipt: Equatable, Sendable {
    public let id: UUID
    public let verdict: ApprovalVerdict
    /// Paid months (`YYYY-MM`) that need a payroll revision because of this approval.
    public let payrollRevisionPeriods: [String]
}

public extension LiveAPI {
    /// Everything this person can decide now, newest first.
    func approvalInbox(
        _ scope: SessionScope, includePayslipQuestions: Bool = false
    ) async -> Result<[ApprovalItem], APIProblem> {
        let decisions = await read(scope) { client in
            let response = try await client.listApprovals().ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let items = try response.data.items.map(ApprovalItem.init)
            let leaves = items.filter { $0.id.kind == .leave }.count
            let attendance = items.filter { $0.id.kind == .attendance }.count
            guard response.data.counts.total == items.count, response.data.counts.leave == leaves,
                  response.data.counts.attendance == attendance, Set(items.map(\.id)).count == items.count
            else { throw APIProblem(.unreachable) }
            return items
        }
        // The new source joins the already authorized inbox. A failed source never looks empty.
        guard case .success = decisions else { return decisions }
        let questions: Result<[PayslipQuestionSummary], APIProblem> = includePayslipQuestions
            ? await payslipQuestions(scope) : .success([])
        switch await (
            decisions,
            peopleHR(waitingDetailsRequests(scope)),
            peopleHR(waitingServiceRequests(scope)),
            questions
        ) {
        case let (.success(items), .success(details), .success(services), .success(questions)):
            let requests = details.map(ApprovalItem.details) + services.map(ApprovalItem.service)
            let all = items + requests.filter(\.canDecide) + questions.map(ApprovalItem.payslipQuestion)
            guard Set(all.map(\.id)).count == all.count else { return .failure(APIProblem(.unreachable)) }
            return .success(all.sorted { $0.createdAt > $1.createdAt })
        case let (.failure(problem), _, _, _), let (_, .failure(problem), _, _),
             let (_, _, .failure(problem), _), let (_, _, _, .failure(problem)):
            return .failure(problem)
        }
    }

    /// The server lists everyone's requests to People HR alone, and says so only by refusing the rest.
    private func peopleHR<Value: Sendable>(_ result: Result<[Value], APIProblem>) -> Result<[Value], APIProblem> {
        if case let .failure(problem) = result, problem.kind == .denied {
            return .success([])
        }
        return result
    }

    /// Other people's leave requests that are visible to this person. A nil status means all.
    func teamLeave(
        _ scope: SessionScope, status: TeamLeaveRequest.Status?
    ) async -> Result<[ApprovalItem], APIProblem> {
        await read(scope) { client in
            let query = Operations.listLeaveRequests.Input.Query(scope: "team", status: status?.rawValue ?? "all")
            let response = try await client.listLeaveRequests(.init(query: query)).ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let items = try response.data.items.map { try ApprovalItem.leave(TeamLeaveRequest($0)) }
            guard Set(items.map(\.id)).count == items.count else { throw APIProblem(.unreachable) }
            return items.sorted { $0.createdAt > $1.createdAt }
        }
    }

    func decideLeave(
        _ scope: SessionScope, key: UUID, id: UUID, verdict: ApprovalVerdict, note: String?
    ) async -> Result<DecisionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let decision: Components.Schemas.PostApprovalsLeaveIdDecisionBody.decisionPayload =
                verdict == .approve ? .approve : .reject
            let response = try await client.postApprovalsLeaveIdDecision(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(decision: decision, note: note))
            ).ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let data = response.data
            return try DecisionReceipt(
                id: data.id, status: data.status.rawValue, periods: data.payrollRevisionPeriods,
                expecting: (id, verdict)
            )
        }
    }

    func decideCorrection(
        _ scope: SessionScope, key: UUID, id: UUID, verdict: ApprovalVerdict, note: String?
    ) async -> Result<DecisionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let decision: Components.Schemas.PostApprovalsAttendanceIdDecisionBody.decisionPayload =
                verdict == .approve ? .approve : .reject
            let response = try await client.postApprovalsAttendanceIdDecision(
                path: .init(id: id.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(decision: decision, note: note))
            ).ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let data = response.data
            return try DecisionReceipt(
                id: data.id, status: data.status.rawValue, periods: [], expecting: (id, verdict)
            )
        }
    }
}
