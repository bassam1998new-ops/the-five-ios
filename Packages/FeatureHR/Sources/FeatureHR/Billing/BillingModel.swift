import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class BillingModel {
    let context: HRFeatureContext
    let summary = LiveLoad<BillingSummary>()
    let invoices = LiveLoad<BillingInvoicePage>()
    private(set) var openingID: UUID?
    private(set) var openProblem: APIProblem?
    private(set) var moreProblem: APIProblem?
    private(set) var isLoadingMore = false
    /// The temporary copy shown by the preview. It is removed as soon as the preview lets go of it.
    var previewURL: URL? {
        didSet {
            if let oldValue, oldValue != previewURL {
                try? FileManager.default.removeItem(at: oldValue)
            }
        }
    }

    private let folder = DocumentPreviewFile.folder()

    init(context: HRFeatureContext) {
        self.context = context
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    func load() async {
        async let summary: Void = loadSummary()
        async let invoices: Void = loadInvoices()
        _ = await (summary, invoices)
    }

    private func loadSummary() async {
        await context.noteEmployeeProblem(
            summary.load { [context] in await context.api.billingSummary(context.scope) }
        )
    }

    private func loadInvoices() async {
        moreProblem = nil
        await context.noteEmployeeProblem(
            invoices.load { [context] in await context.api.billingInvoices(context.scope, offset: 0) }
        )
    }

    func loadMore() async {
        guard let shown = invoices.value, shown.hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        moreProblem = nil
        defer { isLoadingMore = false }
        switch await context.api.billingInvoices(context.scope, offset: shown.invoices.count) {
        case let .success(next):
            guard invoices.value == shown else { return }
            let known = Set(shown.invoices.map(\.id))
            invoices.replace(BillingInvoicePage(
                invoices: shown.invoices + next.invoices.filter { !known.contains($0.id) }, hasMore: next.hasMore
            ))
        case let .failure(problem):
            moreProblem = problem
            context.noteEmployeeProblem(problem)
        }
    }

    func open(_ invoice: BillingInvoice) async {
        guard openingID == nil, invoice.hasPDF else { return }
        openingID = invoice.id
        openProblem = nil
        defer { openingID = nil }
        switch await context.api.billingInvoicePDF(context.scope, id: invoice.id) {
        case let .success(data):
            do {
                previewURL = try DocumentPreviewFile.write(
                    data, named: "\(invoice.number ?? "invoice").pdf", in: folder
                )
            } catch {
                openProblem = APIProblem(.unreachable)
            }
        case let .failure(problem):
            openProblem = problem
            context.noteEmployeeProblem(problem)
        }
    }
}
