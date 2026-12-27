import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// Merge authorized rows without changing the next server offset, even when all rows in a raw
/// slice were unmappable or already shown. Prefer the latest confirmed copy of a repeated invoice.
enum BillingPagination {
    static func append(_ page: BillingInvoicePage, to shown: BillingInvoicePage) -> BillingInvoicePage {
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
        return BillingInvoicePage(invoices: rows, nextOffset: page.nextOffset)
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
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var previewTicket: UUID?
    @ObservationIgnored private var presentedInvoice: BillingInvoice?
    private let admission: BillingAdmission
    @ObservationIgnored private let read: BillingReadAccess
    private let folder = DocumentPreviewFile.folder()

    /// Bound to Quick Look. Closing it removes only this model's own private folder.
    var previewURL: URL? {
        didSet {
            if let oldValue, oldValue != previewURL, ownsPreviewFile(oldValue) {
                try? FileManager.default.removeItem(at: folder)
            }
            if previewURL == nil {
                presentedInvoice = nil
                presentedID = nil
            }
        }
    }

    init(context: HRFeatureContext, admission: BillingAdmission, read: BillingReadAccess? = nil) {
        self.context = context
        self.admission = admission
        let scope = context.scope
        self.read = read ?? context.api.billingReadAccess(scope) { [weak admission] in
            // The workspace may remain admitted while the original Settings page retires.
            // Require the exact page lease again during credential preparation and every wire attempt.
            guard context.space == .management, context.has(.billing), context.can(.management(.settings)),
                  let admission, admission.scope == scope else { return false }
            return admission.checkCurrent()
        }
        context.onRetirement { [weak self] in self?.retireDisplay() }
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func ownsPreviewFile(_ file: URL) -> Bool {
        file.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
    }

    /// An expired/retired local feature is not a reason to reset an otherwise valid session.
    private func authorityProblem(_ currentScope: Bool) -> APIProblem? {
        admission.checkCurrent()
        if !admitted { return APIProblem(.notAvailable) }
        return currentScope ? nil : APIProblem(.signedOut)
    }

    private func resetReads() {
        generation = UUID()
        summary.retire()
        invoices.retire()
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
        admission.follow(self)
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
        let read = read
        async let planAnswer = read.summary()
        async let invoiceAnswer = read.invoices(0)
        let (plan, page) = await (planAnswer, invoiceAnswer)
        let current = await read.scopeIsCurrent()
        guard asked == generation, !Task.isCancelled else { return }
        if let problem = authorityProblem(current) {
            await retireAccess(problem)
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
        let normalized = page.mapError { APIProblem($0.kind) }
        await planLoad.load { plan.mapError { APIProblem($0.kind) } }
        await invoiceLoad.load { normalized }
        // Publish both local results only after the last suspension has rechecked the session.
        let currentAtPublication = await read.scopeIsCurrent()
        guard asked == generation, !Task.isCancelled else { return }
        if let problem = authorityProblem(currentAtPublication) {
            await retireAccess(problem)
            return
        }
        summary = planLoad
        invoices = invoiceLoad
    }

    func loadMore() async {
        admission.checkCurrent()
        guard admitted else {
            retireDisplay()
            return
        }
        guard let shown = invoices.value, let offset = shown.nextOffset, invoices.problem == nil,
              !isRefreshing, !isLoadingMore, !invoices.isLoading else { return }
        let asked = generation
        isLoadingMore = true
        moreProblem = nil
        defer {
            if asked == generation { isLoadingMore = false }
        }
        let result = await read.invoices(offset)
        let current = await read.scopeIsCurrent()
        guard asked == generation, !Task.isCancelled else { return }
        if let problem = authorityProblem(current) {
            await retireAccess(problem)
            return
        }
        switch result {
        case let .success(page):
            invoices.replace(BillingPagination.append(page, to: shown))
            if let presentedInvoice, !stillListed(presentedInvoice) { closePreview() }
        case let .failure(problem):
            if Self.losesAccess(problem) {
                await retireAccess(problem)
            } else {
                moreProblem = APIProblem(problem.kind)
            }
        }
    }

    /// Exact current cached authorized row, not a server revision or atomic PDF metadata fingerprint.
    /// The generated PDF request independently rechecks authority for this invoice ID; there is no
    /// separate invoice revision/readback endpoint.
    private func stillListed(_ invoice: BillingInvoice) -> Bool {
        admitted && !isRefreshing && invoices.problem == nil && !invoices.isLoading && invoice.hasPDF
            && !blocked.contains(invoice.id) && invoices.value?.invoices.contains(invoice) == true
    }

    func open(_ invoice: BillingInvoice) async {
        admission.checkCurrent()
        guard admitted else {
            retireDisplay()
            return
        }
        guard openingID == nil, requireListed(invoice) else { return }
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
        let currentBefore = await read.scopeIsCurrent()
        guard isCurrent(ticket, asked), !Task.isCancelled else { return }
        if let problem = authorityProblem(currentBefore) {
            await retireAccess(problem)
            return
        }
        // Pagination may have replaced this exact row while the scope check was suspended.
        guard requireListed(invoice) else { return }
        let rowCheck = BillingPDFRowCheck { [weak self] in
            guard let self else { return false }
            return isCurrent(ticket, asked) && stillListed(invoice)
        }
        let result = await read.pdf(invoice.id, rowCheck)
        let currentAfter = await read.scopeIsCurrent()
        await finishOpen(result, invoice: invoice, ticket: ticket, asked: asked, currentScope: currentAfter)
    }

    private func requireListed(_ invoice: BillingInvoice) -> Bool {
        guard stillListed(invoice) else {
            openProblem = APIProblem(.notFound)
            failedID = invoice.id
            return false
        }
        return true
    }

    private func finishOpen(
        _ result: Result<Data, APIProblem>, invoice: BillingInvoice, ticket: UUID, asked: UUID, currentScope: Bool
    ) async {
        guard isCurrent(ticket, asked), !Task.isCancelled else { return }
        if let problem = authorityProblem(currentScope) {
            await retireAccess(problem)
            return
        }
        guard requireListed(invoice) else { return }
        switch result {
        case let .success(data):
            present(data, for: invoice)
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

    private func present(_ data: Data, for invoice: BillingInvoice) {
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
        let shouldReport = admitted
        retireDisplay()
        let retired = generation
        let planLoad = summary
        let historyLoad = invoices
        // A billing denial must clear both reads and any private copy. Keep raw provider details out of UI.
        let safe = APIProblem(problem.kind)
        await planLoad.load { .failure(safe) }
        await historyLoad.load { .failure(safe) }
        if generation == retired, shouldReport { context.noteEmployeeProblem(safe) }
    }
}

extension BillingModel {
    private var admitted: Bool {
        context.space == .management && context.has(.billing) && context.can(.management(.settings))
            && admission.scope == context.scope && admission.isCurrent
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
}
