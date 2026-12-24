import CoreAuth
import Foundation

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

/// How a signed file link is fetched. It carries its own access, so no session token goes with it.
public typealias PayslipFileFetch = @Sendable (URL) async throws -> Data

public enum PayslipFile {
    static let sizeLimit = 10 * 1024 * 1024

    public static let download: PayslipFileFetch = { url in
        let session = URLSession(configuration: LiveTransport.configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIProblem(.unreachable) }
        return data
    }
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

    /// The PDF bytes. Only offered when the server turns the feature on.
    func myPayslipPDF(
        _ scope: SessionScope, id: UUID, fetch: PayslipFileFetch = PayslipFile.download
    ) async -> Result<Data, APIProblem> {
        await read(scope) { client in
            let link = try await client.getMyPayslipPdf(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data.signedUrl
            guard let url = URL(string: link), url.scheme == "https", url.host != nil else {
                throw APIProblem(.unreachable)
            }
            let data = try await fetch(url)
            guard data.starts(with: Data("%PDF".utf8)), data.count <= PayslipFile.sizeLimit else {
                throw APIProblem(.unreachable)
            }
            return data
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
