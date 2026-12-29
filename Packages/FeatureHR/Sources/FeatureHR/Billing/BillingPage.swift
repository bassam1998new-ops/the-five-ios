import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

/// What the company pays. Nothing here buys, changes or pays anything.
struct BillingPage: View {
    @State private var model: BillingModel
    @State private var requestedInvoice: BillingInvoice?
    @Environment(\.scenePhase) private var scenePhase

    init(context: HRFeatureContext, admission: BillingAdmission) {
        _model = State(initialValue: BillingModel(context: context, admission: admission))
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
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("title"))
        .task(id: scenePhase == .background) {
            guard scenePhase != .background else { return }
            await model.load()
        }
        .refreshable { await model.load() }
        .task(id: requestedInvoice?.id) {
            guard let invoice = requestedInvoice else { return }
            await model.open(invoice)
            if !Task.isCancelled { requestedInvoice = nil }
        }
        .onDisappear {
            requestedInvoice = nil
            model.cancelOpening()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                requestedInvoice = nil
                model.retireDisplay()
            }
        }
        .quickLookPreview($model.previewURL)
        .accessibilityIdentifier("billing-page")
    }

    private func summary(_ value: BillingSummary) -> some View {
        Section {
            FiveRecordRow(
                value.planName, subtitle: copy("plan"), leading: .symbol("creditcard")
            ) {
                BoardRecordBadge(title: BillingText.status(value.status, copy), tone: BillingText.tone(value.status))
            }
            .accessibilityIdentifier("billing-plan")
            .accessibilityAddTraits(.isHeader)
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
        .privacySensitive()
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
            Text(copy(problem.kind == .notFound ? "open.changed" : "open.failed"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.destructive)
                .accessibilityIdentifier("billing-open-failed")
            if let invoice = model.retryableInvoice {
                Button(copy("open.retry")) { requestedInvoice = invoice }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("billing-pdf-retry")
            } else if problem.kind == .notFound {
                Button(copy("open.refresh")) { Task { await model.load() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("billing-pdf-refresh")
            }
        }
        if page.invoices.isEmpty {
            FiveEmptyRow(systemName: "doc.text", text: copy(page.hasMore ? "invoices.partial" : "invoices.empty"))
                .accessibilityIdentifier(page.hasMore ? "billing-partial-empty" : "billing-empty")
        }
        ForEach(page.invoices) { invoice in
            InvoiceRow(
                invoice: invoice, isOpening: model.openingID == invoice.id,
                canOpen: requestedInvoice == nil && model.canOpen(invoice), copy: copy
            ) {
                requestedInvoice = invoice
            }
        }
        if model.moreProblem != nil {
            Text(copy("more.failed"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.destructive)
                .accessibilityIdentifier("billing-more-failed")
        }
        if model.isLoadingMore {
            ProgressView(copy("more.loading"))
                .accessibilityIdentifier("billing-more-loading")
        } else if page.hasMore {
            Button(copy(model.moreProblem == nil ? "more" : "more.retry")) { Task { await model.loadMore() } }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.isRefreshing)
                .accessibilityIdentifier("billing-more")
        }
    }
}

struct InvoiceRow: View {
    let invoice: BillingInvoice
    let isOpening: Bool
    let canOpen: Bool
    let copy: WorkCopy
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                FiveRecordRow(
                    invoice.number.map { copy("invoice.number", FiveLocalization.isolateLTR($0)) } ?? copy("invoice"),
                    subtitle: copy("issued", copy.day(invoice.issuedDay)), leading: .symbol("doc.text")
                ) {
                    BoardRecordBadge(
                        title: BillingText.status(invoice.status, copy), tone: BillingText.tone(invoice.status)
                    )
                }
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
                FiveButton(copy(isOpening ? "opening" : "open"), role: .secondary, isDisabled: !canOpen, action: open)
                    .accessibilityHint(copy("open.hint"))
                    .accessibilityIdentifier("billing-pdf")
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .privacySensitive()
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
            .font(Font.five.headline)
            .foregroundStyle(Color.five.ink)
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

    static func tone(_ status: String) -> FiveStatusKind? {
        switch status {
        case "active", "trialing": nil
        case "paid": .approved
        case "open", "past_due": .pending
        case "uncollectible": .rejected
        default: .draft
        }
    }

    static func money(_ amount: Decimal, _ currency: String, _ copy: WorkCopy) -> String {
        PayslipsCopy(language: copy.language).money(amount, currency: currency.uppercased())
    }
}
