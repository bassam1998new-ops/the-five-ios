import CoreAuth
import Foundation

/// Management's scoped queue, not the employee's payslip list.
public struct PayslipQuestionSummary: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let employeeName: String?
    public let period: String
    public let category: PayslipProblem.Category?
    public let askedAt: Date
    public let canReply: Bool

    public init(
        id: UUID, employeeName: String?, period: String, category: PayslipProblem.Category?,
        askedAt: Date, canReply: Bool
    ) {
        self.id = id
        self.employeeName = employeeName
        self.period = period
        self.category = category
        self.askedAt = askedAt
        self.canReply = canReply
    }
}

public struct PayslipQuestionMessage: Equatable, Sendable, Identifiable {
    public enum Action: String, Sendable {
        case ask
        case reply
        case resolve
    }

    public let id: UUID
    public let action: Action
    public let text: String
    public let sentAt: Date
}

public struct PayslipQuestionThread: Equatable, Sendable {
    public let requestID: UUID
    public let category: PayslipProblem.Category?
    public let status: PayslipProblem.Status
    public let messages: [PayslipQuestionMessage]
}

public struct PayslipQuestionDetail: Equatable, Sendable {
    public let thread: PayslipQuestionThread
    public let employeeName: String?
    public let period: String
    public let canReply: Bool
    public let superseded: Bool
    public let currency: String
    public let gross: Decimal
    public let net: Decimal
    public let totalDeductions: Decimal
    public let earnings: [PayslipLine]
    public let deductions: [PayslipLine]
}

public struct PayslipQuestionAnswer: Equatable, Sendable {
    public enum Action: String, Sendable {
        case reply
        case resolve
    }

    public static let limit = 300
    public let action: Action
    public let message: String

    public init?(action: Action, message: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1 ... Self.limit).contains(text.utf16.count) else { return nil }
        self.action = action
        self.message = text
    }
}

public extension LiveAPI {
    func payslipQuestions(_ scope: SessionScope) async -> Result<[PayslipQuestionSummary], APIProblem> {
        await read(scope) { client in
            let rows = try await client.getPayslipsQuestions().ok.body.json.data.questions
            let items = try rows.map { row in
                guard ServerDate.isMonth(row.period) else { throw APIProblem(.unreachable) }
                return try PayslipQuestionSummary(
                    id: employeeUUID(row.requestId), employeeName: row.employeeName, period: row.period,
                    category: row.category.flatMap { .init(rawValue: $0.rawValue) },
                    askedAt: employeeInstant(row.askedAt), canReply: row.canReply
                )
            }
            guard Set(items.map(\.id)).count == items.count else { throw APIProblem(.unreachable) }
            return items
        }
    }

    func payslipQuestion(_ scope: SessionScope, id: UUID) async -> Result<PayslipQuestionDetail, APIProblem> {
        await read(scope) { client in
            let data = try await client.getPayslipsQuestionsId(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            let requestID = try employeeUUID(data.requestId)
            guard requestID == id, ServerDate.isMonth(data.period),
                  let status = PayslipProblem.Status(rawValue: data.status.rawValue)
            else { throw APIProblem(.unreachable) }
            let messages = try data.messages.map {
                try questionMessage(id: $0.id, action: $0.action.rawValue, text: $0.message, at: $0.at)
            }
            let thread = try questionThread(
                id: requestID, status: status, category: data.category?.rawValue, messages: messages
            )
            return try PayslipQuestionDetail(
                thread: thread, employeeName: data.employeeName, period: data.period,
                canReply: data.canReply && status == .pending, superseded: data.superseded,
                currency: employeeText(data.currency), gross: employeeAmount(data.gross), net: employeeAmount(data.net),
                totalDeductions: employeeAmount(data.totalDeductions),
                earnings: data.earnings.map {
                    try PayslipLine(label: $0.label, arabicLabel: $0.labelAr, amount: employeeAmount($0.amount))
                },
                deductions: data.deductions.map {
                    try PayslipLine(label: $0.label, arabicLabel: $0.labelAr, amount: employeeAmount($0.amount))
                }
            )
        }
    }

    func answerPayslipQuestion(
        _ scope: SessionScope, key: UUID, id: UUID, answer: PayslipQuestionAnswer
    ) async -> Result<UUID, APIProblem> {
        let result: Result<UUID, APIProblem> = await write(scope, key: key) { client, header in
            let action: Components.Schemas.PostPayslipsQuestionsIdAnswerBody.actionPayload =
                answer.action == .reply ? .reply : .resolve
            let data = try await client.postPayslipsQuestionsIdAnswer(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(action: action, message: answer.message))
            ).ok.body.json.data
            guard UUID(uuidString: data.requestId) == id else { throw APIProblem(.outcomeUnknown) }
            return id
        }
        guard await authorization.owns(scope) else { return .failure(APIProblem(.signedOut)) }
        // Even a replayed success without a readable receipt must match the stored message's exact
        // operation UUID and thread. Never infer a write from matching text or an absent queue row.
        if case let .failure(problem) = result, problem.kind == .savedEarlier {
            guard case let .success(detail) = await payslipQuestion(scope, id: id),
                  detail.thread.messages.contains(where: {
                      $0.id == key && $0.action.rawValue == answer.action.rawValue && $0.text == answer.message
                  })
            else { return .failure(APIProblem(.outcomeUnknown)) }
            return .success(id)
        }
        return result
    }

    /// Opens the employee's own question by the item UUID from their authenticated bell link.
    /// Its request UUID is different from the item UUID. A management ID is never tried as an item.
    func ownPayslipQuestion(
        _ scope: SessionScope, itemID: UUID
    ) async -> Result<PayslipQuestionThread, APIProblem> {
        await read(scope) { client in
            let data = try await client.getPayslipsMeIdProblem(path: .init(id: itemID.uuidString.lowercased()))
                .ok.body.json.data
            guard let requestID = data.requestId, let status = data.status,
                  let decodedStatus = PayslipProblem.Status(rawValue: status.rawValue)
            else { throw APIProblem(.notFound) }
            return try questionThread(
                id: employeeUUID(requestID), status: decodedStatus, category: data.category?.rawValue,
                messages: data.messages.map {
                    try questionMessage(id: $0.id, action: $0.action.rawValue, text: $0.message, at: $0.at)
                }
            )
        }
    }
}

private func questionThread(
    id: UUID, status: PayslipProblem.Status, category: String?, messages: [PayslipQuestionMessage]
) throws -> PayslipQuestionThread {
    guard Set(messages.map(\.id)).count == messages.count, !messages.isEmpty else {
        throw APIProblem(.unreachable)
    }
    return PayslipQuestionThread(
        requestID: id, category: category.flatMap(PayslipProblem.Category.init(rawValue:)),
        status: status, messages: messages
    )
}

private func questionMessage(id: String, action: String, text: String, at: String) throws -> PayslipQuestionMessage {
    guard let action = PayslipQuestionMessage.Action(rawValue: action) else { throw APIProblem(.unreachable) }
    return try PayslipQuestionMessage(id: employeeUUID(id), action: action, text: text, sentAt: employeeInstant(at))
}
