import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// Page offsets count server rows consumed, not how many unique invoices are visible. If an
/// invoice appears twice after a newer issue shifts the history, prefer its latest confirmed row.
struct BillingPagination {
    private(set) var nextOffset = 0

    mutating func first(_ page: BillingInvoicePage) -> BillingInvoicePage {
        nextOffset = 0
        return append(page, to: BillingInvoicePage(invoices: [], hasMore: true))
    }

    mutating func append(_ page: BillingInvoicePage, to shown: BillingInvoicePage) -> BillingInvoicePage {
        nextOffset += page.invoices.count
        var rows = shown.invoices
        var indexes: [UUID: Int] = [:]
        for (index, invoice) in rows.enumerated() { indexes[invoice.id] = index }
        for invoice in page.invoices {
            if let index = indexes[invoice.id] {
                rows[index] = invoice
            } else {
                indexes[invoice.id] = rows.count
                rows.append(invoice)
            }
        }
        return BillingInvoicePage(invoices: rows, hasMore: page.hasMore && !page.invoices.isEmpty)
    }
}

@MainActor
@Observable
final class BillingModel {
    let context: HRFeatureContext
    private(set) var summary = LiveLoad<BillingSummary>()
    private(set) var invoices = LiveLoad<BillingInvoicePage>()
    private(set) var openingID: UUID?
    private(set) var presentedID: UUID?
    private(set) var openProblem: APIProblem?
    private(set) var moreProblem: APIProblem?
    private(set) var isLoadingMore = false
    private(set) var isRefreshing = false
    private(set) var failedID: UUID?
    /// Unavailable documents require a fresh invoice list before another attempt.
    private var blocked = Set<UUID>()
    @ObservationIgnored private var pagination = BillingPagination()
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var previewTicket: UUID?
    @ObservationIgnored private var presentedInvoice: BillingInvoice?
    @ObservationIgnored private let readPDF: @MainActor (UUID) async -> Result<Data, APIProblem>
    private let folder = DocumentPreviewFile.folder()

    /// Bound to Quick Look. Closing it removes only this model's own private folder.
    var previewURL: URL? {
        didSet {
            if let oldValue, oldValue != previewURL,
               oldValue.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
            {
                try? FileManager.default.removeItem(at: folder)
            }
            if previewURL == nil {
                presentedInvoice = nil
                presentedID = nil
            }
        }
    }

    init(context: HRFeatureContext, readPDF: (@MainActor (UUID) async -> Result<Data, APIProblem>)? = nil) {
        self.context = context
        self.readPDF = readPDF ?? { await context.api.billingInvoicePDF(context.scope, id: $0) }
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private var admitted: Bool {
        context.has(.billing) && context.can(.management(.settings))
    }

    private func resetReads() {
        generation = UUID()
        summary = LiveLoad()
        invoices = LiveLoad()
        pagination = BillingPagination()
        blocked.removeAll()
        moreProblem = nil
        isLoadingMore = false
        closePreview()
    }

    /// Backgrounding clears previously authorized records, retires every outstanding read and private copy.
    /// Foregrounding uses the same fresh generated reads as opening the page.
    func retireDisplay() {
        resetReads()
        isRefreshing = false
    }

    func load() async {
        // A fresh authority check must not leave previous amounts or a PDF visible while it runs.
        resetReads()
        let asked = generation
        isRefreshing = true
        defer {
            if asked == generation { isRefreshing = false }
        }
        guard admitted else {
            await retireAccess(APIProblem(.notAvailable))
            return
        }
        let api = context.api
        let scope = context.scope
        async let planAnswer = api.billingSummary(scope)
        async let invoiceAnswer = api.billingInvoices(scope, offset: 0)
        let (plan, page) = await (planAnswer, invoiceAnswer)
        let current = await api.billingScopeIsCurrent(scope)
        guard asked == generation, !Task.isCancelled else { return }
        guard current else {
            await retireAccess(APIProblem(.signedOut))
            return
        }
        // These two reads have one billing authority. Do not publish a partially denied overview.
        if case let .failure(problem) = plan, Self.losesAccess(problem) {
            await retireAccess(problem)
            return
        }
        if case let .failure(problem) = page, Self.losesAccess(problem) {
            await retireAccess(problem)
            return
        }
        let planLoad = LiveLoad<BillingSummary>()
        let invoiceLoad = LiveLoad<BillingInvoicePage>()
        let normalized = page.map { pagination.first($0) }.mapError { APIProblem($0.kind) }
        await planLoad.load { plan.mapError { APIProblem($0.kind) } }
        await invoiceLoad.load { normalized }
        // Publish both local results only after the last suspension has rechecked the session.
        let currentAtPublication = await api.billingScopeIsCurrent(scope)
        guard asked == generation, !Task.isCancelled else { return }
        guard currentAtPublication else {
            await retireAccess(APIProblem(.signedOut))
            return
        }
        summary = planLoad
        invoices = invoiceLoad
    }

    func loadMore() async {
        guard admitted, let shown = invoices.value, shown.hasMore, invoices.problem == nil,
              !isRefreshing, !isLoadingMore, !invoices.isLoading else { return }
        let asked = generation
        isLoadingMore = true
        moreProblem = nil
        defer {
            if asked == generation { isLoadingMore = false }
        }
        let result = await context.api.billingInvoices(context.scope, offset: pagination.nextOffset)
        let current = await context.api.billingScopeIsCurrent(context.scope)
        guard asked == generation, !Task.isCancelled else { return }
        guard current else {
            await retireAccess(APIProblem(.signedOut))
            return
        }
        switch result {
        case let .success(page):
            invoices.replace(pagination.append(page, to: shown))
            if let presentedInvoice, !stillListed(presentedInvoice) { closePreview() }
        case let .failure(problem):
            if Self.losesAccess(problem) {
                await retireAccess(problem)
            } else {
                moreProblem = APIProblem(problem.kind)
            }
        }
    }

    private func stillListed(_ invoice: BillingInvoice) -> Bool {
        admitted && !isRefreshing && invoices.problem == nil && !invoices.isLoading && invoice.hasPDF
            && !blocked.contains(invoice.id) && invoices.value?.invoices.contains(invoice) == true
    }

    func canOpen(_ invoice: BillingInvoice) -> Bool {
        openingID == nil && stillListed(invoice)
    }

    var retryableInvoice: BillingInvoice? {
        guard let problem = openProblem, [.unreachable, .tooMany].contains(problem.kind),
              let failedID, let invoice = invoices.value?.invoices.first(where: { $0.id == failedID }),
              canOpen(invoice) else { return nil }
        return invoice
    }

    func open(_ invoice: BillingInvoice) async {
        guard openingID == nil else { return }
        guard stillListed(invoice) else {
            openProblem = APIProblem(.notFound)
            failedID = invoice.id
            return
        }
        closePreview()
        let ticket = UUID()
        let asked = generation
        previewTicket = ticket
        openingID = invoice.id
        defer {
            if previewTicket == ticket {
                previewTicket = nil
                openingID = nil
            }
        }
        let currentBefore = await context.api.billingScopeIsCurrent(context.scope)
        guard isCurrent(ticket, asked), !Task.isCancelled else { return }
        guard currentBefore else {
            await retireAccess(APIProblem(.signedOut))
            return
        }
        let result = await readPDF(invoice.id)
        let currentAfter = await context.api.billingScopeIsCurrent(context.scope)
        guard isCurrent(ticket, asked), !Task.isCancelled else { return }
        guard currentAfter else {
            await retireAccess(APIProblem(.signedOut))
            return
        }
        guard stillListed(invoice) else {
            openProblem = APIProblem(.notFound)
            failedID = invoice.id
            return
        }
        switch result {
        case let .success(data):
            do {
                // The server sanitizes payment/checkout annotations. The temp name contains no invoice number.
                let file = try DocumentPreviewFile.write(data, named: "invoice.pdf", in: folder)
                presentedInvoice = invoice
                presentedID = invoice.id
                previewURL = file
            } catch {
                try? FileManager.default.removeItem(at: folder)
                openProblem = APIProblem(.unreachable)
                failedID = invoice.id
            }
        case let .failure(problem):
            if Self.losesAccess(problem, missingIsLoss: false) {
                await retireAccess(problem)
            } else {
                if problem.kind == .notFound { blocked.insert(invoice.id) }
                openProblem = APIProblem(problem.kind)
                failedID = invoice.id
            }
        }
    }

    private func isCurrent(_ ticket: UUID, _ asked: UUID) -> Bool {
        generation == asked && previewTicket == ticket
    }

    /// A disappearing page cancels a late open but does not remove the file Quick Look is presenting.
    func cancelOpening() {
        previewTicket = nil
        openingID = nil
    }

    /// Used for refresh, lost access and backgrounding as well as explicit dismissal.
    func closePreview() {
        cancelOpening()
        previewURL = nil
        openProblem = nil
        failedID = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private static func losesAccess(_ problem: APIProblem, missingIsLoss: Bool = true) -> Bool {
        [.signedOut, .denied, .notAvailable, .updateRequired].contains(problem.kind)
            || (missingIsLoss && problem.kind == .notFound)
    }

    private func retireAccess(_ problem: APIProblem) async {
        retireDisplay()
        let retired = generation
        let planLoad = summary
        let historyLoad = invoices
        // A billing denial must clear both reads and any private copy. Keep raw provider details out of UI.
        let safe = APIProblem(problem.kind)
        await planLoad.load { .failure(safe) }
        await historyLoad.load { .failure(safe) }
        if generation == retired { context.noteEmployeeProblem(safe) }
    }
}
