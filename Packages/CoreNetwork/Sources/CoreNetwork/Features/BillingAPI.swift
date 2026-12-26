import CoreAuth
import Foundation
import OpenAPIRuntime

/// Read-only: the app shows what the company pays and never starts or changes a payment.
public struct BillingSummary: Sendable, Equatable {
    public let planName: String
    public let status: String
    public let interval: String?
    public let price: Decimal?
    public let currency: String?
    public let seatCount: Int
    public let seatLimit: Int?
    public let dinaUsage: Int
    public let dinaLimit: Int?
    public let renewalDay: String?
    public let cancelsAtPeriodEnd: Bool
    public let noticeEnglish: String?
    public let noticeArabic: String?
}

public struct BillingInvoice: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let number: String?
    public let status: String
    public let currency: String
    public let subtotal: Decimal
    public let discount: Decimal
    public let tax: Decimal
    public let total: Decimal
    public let periodStartDay: String?
    public let periodEndDay: String?
    public let issuedDay: String
    public let dueDay: String?
    public let paidDay: String?
    public let memo: String?
    public let hasPDF: Bool
}

public struct BillingInvoicePage: Sendable, Equatable {
    public let invoices: [BillingInvoice]
    public let hasMore: Bool

    public init(invoices: [BillingInvoice], hasMore: Bool) {
        self.invoices = invoices
        self.hasMore = hasMore
    }
}

public extension LiveAPI {
    func billingSummary(_ scope: SessionScope) async -> Result<BillingSummary, APIProblem> {
        await read(scope) { client in
            let data = try await client.getBillingSummary().ok.body.json.data
            var price: Decimal?
            if let minor = data.amountMinor {
                guard let currency = data.currency else { throw APIProblem(.unreachable) }
                price = try BillingWire.amount(minor, currency)
            }
            return try BillingSummary(
                planName: data.planName, status: data.status, interval: data.billingInterval, price: price,
                currency: data.currency, seatCount: data.seatCount, seatLimit: data.seatLimit,
                dinaUsage: data.dinaUsage, dinaLimit: data.dinaLimit,
                renewalDay: DocumentsWire.day(data.renewalDate), cancelsAtPeriodEnd: data.cancelAtPeriodEnd,
                noticeEnglish: WorkToolsWire.text(data.billingNoticeEn),
                noticeArabic: WorkToolsWire.text(data.billingNoticeAr)
            )
        }
    }

    func billingInvoices(_ scope: SessionScope, offset: Int) async -> Result<BillingInvoicePage, APIProblem> {
        await read(scope) { client in
            let data = try await client.listBillingInvoices(query: .init(limit: 24, offset: offset))
                .ok.body.json.data
            // Page identity and coverage come from the actual generated response.
            guard offset >= 0, data.offset == offset, data.limit == 24,
                  data.invoices.count <= data.limit, !data.hasMore || !data.invoices.isEmpty
            else {
                throw APIProblem(.unreachable)
            }
            let invoices = try data.invoices.map { item in
                try BillingInvoice(
                    id: AttendanceWire.id(item.id), number: WorkToolsWire.text(item.invoiceNumber),
                    status: item.status, currency: item.currency,
                    subtotal: BillingWire.amount(item.subtotalMinor, item.currency),
                    discount: BillingWire.amount(item.discountMinor, item.currency),
                    tax: BillingWire.amount(item.taxMinor, item.currency),
                    total: BillingWire.amount(item.totalMinor, item.currency),
                    periodStartDay: DocumentsWire.day(item.periodStart),
                    periodEndDay: DocumentsWire.day(item.periodEnd),
                    issuedDay: WorkplaceTime.day(of: AttendanceWire.instant(item.issuedAt)),
                    dueDay: DocumentsWire.day(item.dueAt), paidDay: DocumentsWire.day(item.paidAt),
                    memo: WorkToolsWire.text(item.memo), hasPDF: item.hasPdf
                )
            }
            guard Set(invoices.map(\.id)).count == invoices.count else { throw APIProblem(.unreachable) }
            return BillingInvoicePage(invoices: invoices, hasMore: data.hasMore)
        }
    }

    func billingInvoicePDF(_ scope: SessionScope, id: UUID) async -> Result<Data, APIProblem> {
        await read(scope) { client in
            let body = try await client.getBillingInvoicePdf(path: .init(id: id.uuidString.lowercased())).ok.body.pdf
            let data = try await Data(collecting: body, upTo: 10 * 1024 * 1024)
            guard DocumentDownloadType.matches(data, contentType: "application/pdf") else {
                throw APIProblem(.unreachable)
            }
            return data
        }
    }

    /// Recheck after a suspended feature read, before writing any private preview bytes.
    func billingScopeIsCurrent(_ scope: SessionScope) async -> Bool {
        await authorization.owns(scope) && !Task.isCancelled
    }
}

enum BillingWire {
    /// Currencies whose smallest unit is not a hundredth (ISO 4217).
    private static let thousandths: Set = ["BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND"]
    private static let whole: Set = [
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG", "RWF", "UGX", "VND", "VUV", "XAF", "XOF",
        "XPF",
    ]

    static func amount(_ minor: Int, _ currency: String) throws -> Decimal {
        guard currency.range(of: #"^[A-Za-z]{3}$"#, options: .regularExpression) != nil else {
            throw APIProblem(.unreachable)
        }
        let code = currency.uppercased()
        let digits = thousandths.contains(code) ? 3 : whole.contains(code) ? 0 : 2
        return Decimal(sign: minor < 0 ? .minus : .plus, exponent: -digits, significand: Decimal(minor.magnitude))
    }
}
