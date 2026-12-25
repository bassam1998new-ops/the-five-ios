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

public extension LiveAPI {
    func myPayslips(_ scope: SessionScope) async -> Result<[PayslipSummary], APIProblem> {
        await read(scope) { client in
            try await client.listMyPayslips().ok.body.json.data.payslips.map { row in
                try payslipSummary(
                    id: row.id, period: row.period, currency: row.currency, net: row.net, paidAt: row.paidAt
                )
            }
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
            return try await Data(collecting: body, upTo: 10 * 1024 * 1024)
        }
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
