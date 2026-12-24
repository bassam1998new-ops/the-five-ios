import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

/// What the company pays. Nothing here buys, changes or pays anything.
struct BillingPage: View {
    @State private var model: BillingModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: BillingModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Billing")
    }

    var body: some View {
        List {
            RecordRows(load: model.summary, language: copy.language, retry: model.load) { summary($0) }
            Section(copy("invoices")) {
                RecordRows(load: model.invoices, language: copy.language, retry: model.load) { invoices($0) }
            }
        }
        .navigationTitle(copy("title"))
        .task { await model.load() }
        .refreshable { await model.load() }
        .quickLookPreview($model.previewURL)
    }

    private func summary(_ value: BillingSummary) -> some View {
        Section {
            LabeledContent(copy("plan"), value: value.planName)
                .accessibilityIdentifier("billing-plan")
            LabeledContent(copy("status"), value: BillingText.status(value.status, copy))
            if let price = value.price, let currency = value.currency {
                LabeledContent(copy("price"), value: priceText(price, currency, value.interval))
            }
            LabeledContent(copy("seats"), value: used(value.seatCount, of: value.seatLimit))
            LabeledContent(copy("dina"), value: used(value.dinaUsage, of: value.dinaLimit))
            if let day = value.renewalDay {
                Text(copy(value.cancelsAtPeriodEnd ? "ends" : "renews", copy.day(day)))
            }
            if let notice = copy.language == .arabic ? value.noticeArabic : value.noticeEnglish {
                Text(notice)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func priceText(_ price: Decimal, _ currency: String, _ interval: String?) -> String {
        let amount = BillingText.money(price, currency, copy)
        switch interval {
        case "month", "monthly": return copy("price.monthly", amount)
        case "year", "yearly", "annual": return copy("price.yearly", amount)
        default: return amount
        }
    }

    private func used(_ count: Int, of limit: Int?) -> String {
        guard let limit else { return copy.number(count) }
        return copy("used.of").replacingOccurrences(of: "%1", with: copy.number(count))
            .replacingOccurrences(of: "%2", with: copy.number(limit))
    }

    @ViewBuilder
    private func invoices(_ page: BillingInvoicePage) -> some View {
        if let problem = model.openProblem {
            Text(problem.message ?? copy("open.failed"))
                .foregroundStyle(Color.five.destructive)
                .accessibilityIdentifier("billing-open-failed")
        }
        if page.invoices.isEmpty {
            Text(copy("invoices.empty"))
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityIdentifier("billing-empty")
        }
        ForEach(page.invoices) { invoice in
            InvoiceRow(invoice: invoice, isOpening: model.openingID == invoice.id, copy: copy) {
                Task { await model.open(invoice) }
            }
            .disabled(model.openingID != nil)
        }
        if let problem = model.moreProblem {
            Text(problem.message ?? LiveCopy.title(problem, language: copy.language))
                .foregroundStyle(Color.five.destructive)
        }
        if page.hasMore {
            Button(copy("more")) { Task { await model.loadMore() } }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.isLoadingMore)
                .accessibilityIdentifier("billing-more")
        }
    }
}

struct InvoiceRow: View {
    let invoice: BillingInvoice
    let isOpening: Bool
    let copy: WorkCopy
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(invoice.number.map { copy("invoice.number", FiveLocalization.isolateLTR($0)) }
                    ?? copy("invoice"))
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text(BillingText.status(invoice.status, copy))
                Text(copy("issued", copy.day(invoice.issuedDay)))
                if let start = invoice.periodStartDay, let end = invoice.periodEndDay {
                    Text(copy("period").replacingOccurrences(of: "%1", with: copy.day(start))
                        .replacingOccurrences(of: "%2", with: copy.day(end)))
                }
                if let day = invoice.paidDay {
                    Text(copy("paid", copy.day(day)))
                } else if let day = invoice.dueDay {
                    Text(copy("due", copy.day(day)))
                }
                amounts
                if let memo = invoice.memo {
                    Text(memo)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("billing-invoice")
            if invoice.hasPDF {
                Button(copy(isOpening ? "opening" : "open"), action: open)
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("billing-pdf")
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var amounts: some View {
        if invoice.discount != 0 || invoice.tax != 0 {
            amount("subtotal", invoice.subtotal)
        }
        if invoice.discount != 0 {
            amount("discount", invoice.discount)
        }
        if invoice.tax != 0 {
            amount("tax", invoice.tax)
        }
        amount("total", invoice.total)
    }

    private func amount(_ key: String, _ value: Decimal) -> some View {
        Text("\(copy(key)): \(BillingText.money(value, invoice.currency, copy))")
    }
}

enum BillingText {
    private static let statuses: Set = [
        "active", "trialing", "past_due", "canceled", "paid", "open", "void", "draft", "uncollectible",
    ]

    static func status(_ status: String, _ copy: WorkCopy) -> String {
        copy(statuses.contains(status) ? "status.\(status)" : "status.other")
    }

    static func money(_ amount: Decimal, _ currency: String, _ copy: WorkCopy) -> String {
        PayslipsCopy(language: copy.language).money(amount, currency: currency.uppercased())
    }
}
