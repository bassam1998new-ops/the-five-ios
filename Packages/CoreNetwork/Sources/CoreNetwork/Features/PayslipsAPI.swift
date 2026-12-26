import CoreAuth
import Foundation
import OpenAPIRuntime

public struct PayslipSummary: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    /// `yyyy-MM`.
    public let period: String
    public let currency: String
    public let net: Decimal
    /// The calendar day or instant the server recorded. Nil while not paid.
    public let paidAt: PayslipPaidDate?
}

public enum PayslipPaidDate: Sendable, Equatable, Hashable {
    case day(String)
    case instant(Date)
}

public enum PayslipPaymentMethod: Sendable, Equatable {
    case bank
    case cash
    case wallet
    case card
    case instapay
    case other

    init(_ text: String) {
        self = switch text {
        case "bank": .bank
        case "cash": .cash
        case "wallet": .wallet
        case "visa": .card
        case "instapay": .instapay
        default: .other
        }
    }
}

public struct PayslipLine: Sendable, Equatable {
    public let label: String
    public let arabicLabel: String
    public let amount: Decimal
}

public struct PayslipDetail: Sendable, Equatable {
    public let summary: PayslipSummary
    public let employeeName: String?
    public let companyName: String?
    public let paymentMethod: PayslipPaymentMethod?
    /// Masked by the server; the full number is never sent.
    public let account: String?
    public let earnings: [PayslipLine]
    public let deductions: [PayslipLine]
    public let totalEarnings: Decimal
    public let totalDeductions: Decimal
}

/// What the person reported about one of their payslips, and the answers.
public struct PayslipProblem: Sendable, Equatable {
    /// The line of the payslip it is about.
    public enum Category: String, Sendable, CaseIterable {
        case salary
        case bonus
        case deduction
        case other
    }

    public enum Status: String, Sendable {
        case pending
        case done
        case declined
        case cancelled
    }

    public struct Message: Sendable, Equatable {
        public let isAnswer: Bool
        public let text: String
        public let sentAt: Date
    }

    /// Nil until something was sent.
    public let status: Status?
    public let category: Category?
    /// False when a newer payslip replaced this one.
    public let canAsk: Bool
    public let messages: [Message]
}

public struct PayslipProblemDraft: Sendable, Equatable {
    /// The longest message.
    public static let limit = 500

    public let category: PayslipProblem.Category
    public let message: String

    public init(category: PayslipProblem.Category, message: String) {
        self.category = category
        self.message = message
    }
}

public extension LiveAPI {
    func payslipProblem(_ scope: SessionScope, id: UUID) async -> Result<PayslipProblem, APIProblem> {
        await read(scope) { client in
            let data = try await client.getPayslipsMeIdProblem(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            return try PayslipProblem(
                status: data.status.flatMap { .init(rawValue: $0.rawValue) },
                category: data.category.flatMap { .init(rawValue: $0.rawValue) },
                canAsk: data.canAsk,
                messages: data.messages.map {
                    try .init(isAnswer: $0.action != .ask, text: $0.message, sentAt: employeeInstant($0.at))
                }
            )
        }
    }

    /// The answer is the id of the request the message belongs to.
    func sendPayslipProblem(
        _ scope: SessionScope, key: UUID, id: UUID, draft: PayslipProblemDraft
    ) async -> Result<UUID, APIProblem> {
        let category: Components.Schemas.PostPayslipsMeIdProblemBody.categoryPayload = switch draft.category {
        case .salary: .salary
        case .bonus: .bonus
        case .deduction: .deduction
        case .other: .other
        }
        return await write(scope, key: key) { client, header in
            let data = try await client.postPayslipsMeIdProblem(
                path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(category: category, message: draft.message))
            ).ok.body.json.data
            return try employeeUUID(data.requestId)
        }
    }

    func myPayslips(_ scope: SessionScope) async -> Result<[PayslipSummary], APIProblem> {
        await read(scope) { client in
            let rows = try await client.listMyPayslips().ok.body.json.data.payslips.map { row in
                try payslipSummary(
                    id: row.id, period: row.period, currency: row.currency, net: row.net, paidAt: row.paidAt
                )
            }
            guard Set(rows.map(\.id)).count == rows.count else { throw APIProblem(.unreachable) }
            return rows
        }
    }

    func myPayslip(_ scope: SessionScope, id: UUID) async -> Result<PayslipDetail, APIProblem> {
        await read(scope) { client in
            let data = try await client.getMyPayslipDetail(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            let summary = try payslipSummary(
                id: data.id, period: data.period, currency: data.currency, net: data.net, paidAt: data.paidAt
            )
            guard summary.id == id else { throw APIProblem(.unreachable) }
            return try PayslipDetail(
                summary: summary, employeeName: data.employeeName, companyName: data.companyName,
                paymentMethod: data.paymentMethod.map(PayslipPaymentMethod.init), account: data.account,
                earnings: data.earnings.map {
                    try PayslipLine(label: $0.label, arabicLabel: $0.labelAr, amount: employeeAmount($0.amount))
                },
                deductions: data.deductions.map {
                    try PayslipLine(label: $0.label, arabicLabel: $0.labelAr, amount: employeeAmount($0.amount))
                },
                totalEarnings: employeeAmount(data.totalEarnings),
                totalDeductions: employeeAmount(data.totalDeductions)
            )
        }
    }

    /// The bytes of the caller's own payslip as a PDF. Only offered when the server turns the feature on.
    /// They are private: nothing on the way keeps a copy.
    func myPayslipPDF(_ scope: SessionScope, id: UUID) async -> Result<Data, APIProblem> {
        await read(scope) { client in
            let body = try await client.getMyPayslipPdf(path: .init(id: id.uuidString.lowercased())).ok.body.pdf
            let bytes = try await Data(collecting: body, upTo: 10 * 1024 * 1024)
            // The generated response already admits application/pdf. A non-PDF or truncated answer
            // must never be written to the system viewer as if it were a valid payslip document.
            guard bytes.starts(with: Data("%PDF-".utf8)),
                  bytes.suffix(1024).range(of: Data("%%EOF".utf8)) != nil
            else { throw APIProblem(.unreachable) }
            return bytes
        }
    }

    func payslipScopeIsCurrent(_ scope: SessionScope) async -> Bool {
        await authorization.owns(scope) && !Task.isCancelled
    }
}

private func payslipSummary(
    id: String, period: String, currency: String, net: Double, paidAt: String?
) throws -> PayslipSummary {
    guard ServerDate.isMonth(period) else { throw APIProblem(.unreachable) }
    let paid: PayslipPaidDate? = try paidAt.map {
        try ServerDate.isDay($0) ? .day($0) : .instant(employeeInstant($0))
    }
    return try PayslipSummary(
        id: employeeUUID(id), period: period, currency: employeeText(currency), net: employeeAmount(net), paidAt: paid
    )
}
