import CoreContracts
import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
public final class PayslipsModel {
    public let context: HRFeatureContext
    public let payslips = LiveLoad<[PayslipSummary]>()
    public private(set) var detail = LiveLoad<PayslipDetail>()
    public private(set) var pdfProblem: APIProblem?
    public private(set) var isOpeningPDF = false
    public private(set) var pdfURL: URL?
    private(set) var requiresPDFReview = false
    private var isBackgrounded = false
    @ObservationIgnored private var detailID: UUID?
    /// Kept by payslip, so a message still waiting to be checked survives leaving its page.
    @ObservationIgnored private var problems: [UUID: PayslipProblemModel] = [:]
    /// A separate protected folder for this scope-bound model, not a shared filename.
    private let pdfFolder = PayslipFileCopy.folder()
    /// Moves on when the file is removed, so an earlier answer cannot restore a closed preview.
    @ObservationIgnored private var pdfTicket = 0
    @ObservationIgnored private let readDetail: @MainActor (UUID) async -> Result<PayslipDetail, APIProblem>
    @ObservationIgnored private let readPDF: @MainActor (UUID) async -> Result<Data, APIProblem>

    public convenience init(context: HRFeatureContext) {
        self.init(
            context: context,
            readDetail: { id in await context.api.myPayslip(context.scope, id: id) },
            readPDF: { id in await context.api.myPayslipPDF(context.scope, id: id) }
        )
    }

    /// The production path always uses the generated own-issued detail and PDF operations.
    /// Tests can pause a response or present a changed detail without a real employee or file.
    init(
        context: HRFeatureContext,
        readDetail: @escaping @MainActor (UUID) async -> Result<PayslipDetail, APIProblem>,
        readPDF: @escaping @MainActor (UUID) async -> Result<Data, APIProblem>
    ) {
        self.context = context
        self.readDetail = readDetail
        self.readPDF = readPDF
    }

    deinit { PayslipFileCopy.remove(pdfFolder) }

    /// A linked personal grant is independent of being allowed into Management or limited Work Space.
    private var mayRead: Bool {
        context.space == .employee && context.employeeID != nil && context.can(.employee(.payslips))
            && context.has(.payslips)
    }

    public var canOpenPDF: Bool {
        mayRead && context.has(.payslipPDF)
    }

    var canRequestPDF: Bool {
        canOpenPDF && !isBackgrounded && !isOpeningPDF && !detail.isLoading && detail.problem == nil
            && detail.value?.summary.id == detailID && detailID != nil
    }

    func problemModel(for id: UUID) -> PayslipProblemModel {
        if let model = problems[id] {
            return model
        }
        let model = PayslipProblemModel(context: context, payslipID: id)
        problems[id] = model
        return model
    }

    public func load() async {
        if pdfURL == nil { removePDF() }
        guard mayRead else {
            removePDF()
            await payslips.load(fresh: true) { .failure(APIProblem(.denied)) }
            return
        }
        let problem = await payslips.load { await context.api.myPayslips(context.scope) }
        if let problem, [.signedOut, .denied, .updateRequired, .notFound, .notAvailable].contains(problem.kind) {
            removePDF()
            detailID = nil
            await detail.load(fresh: true) { .failure(problem) }
            problems.values.forEach { $0.write.retire() }
            problems.removeAll()
        }
        if !Task.isCancelled { context.noteEmployeeProblem(problem) }
    }

    /// Retire the visible detail as well as the private copy synchronously before foreground
    /// access is rechecked. A pending read retains only its detached load, never the visible one.
    func retireForBackground() {
        guard !isBackgrounded else { return }
        isBackgrounded = true
        clearDetail()
    }

    /// An inactive system presentation is not a background transition. Only re-read when a detail
    /// was retired, never loaded, or failed, so a healthy active Quick Look stays open.
    func activateDetail(_ id: UUID) async {
        guard !Task.isCancelled else { return }
        isBackgrounded = false
        guard detailID != id || detail.value == nil || detail.problem != nil else { return }
        await loadDetail(id)
    }

    func closeDetail(_ id: UUID) {
        guard detailID == id, pdfURL == nil else { return }
        clearDetail()
    }

    private func clearDetail() {
        removePDF()
        detailID = nil
        detail = LiveLoad()
    }

    public func loadDetail(_ id: UUID) async {
        guard !isBackgrounded, !Task.isCancelled else { return }
        removePDF()
        detailID = id
        let load = LiveLoad<PayslipDetail>()
        detail = load
        let problem = await load.load {
            guard mayRead else { return .failure(APIProblem(.denied)) }
            let result = await readDetail(id)
            guard case let .success(value) = result else { return result }
            guard value.summary.id == id else { return .failure(APIProblem(.unreachable)) }
            guard await context.api.payslipScopeIsCurrent(context.scope) else {
                return .failure(APIProblem(.signedOut))
            }
            return result
        }
        guard detail === load, detailID == id, !isBackgrounded, !Task.isCancelled else { return }
        context.noteEmployeeProblem(problem)
    }

    /// A file belongs to the exact issued record just reviewed, not a guessed month or the next item.
    /// The contract does not expose an atomic PDF revision. Compare the typed detail before and after
    /// the bounded download; if it changed, show the new detail and require another explicit tap.
    public func openPDF(_ id: UUID) async {
        guard canRequestPDF, detailID == id, let reviewed = detail.value, reviewed.summary.id == id else { return }
        removePDF()
        let ticket = pdfTicket
        isOpeningPDF = true
        defer {
            if ticket == pdfTicket { isOpeningPDF = false }
        }
        guard await checkReviewed(reviewed, id: id, ticket: ticket) else { return }
        let result = await readPDF(id)
        guard current(id: id, ticket: ticket) else { return }
        switch result {
        case let .success(data):
            guard await checkReviewed(reviewed, id: id, ticket: ticket) else { return }
            guard await context.api.payslipScopeIsCurrent(context.scope) else {
                await refusedDetail(APIProblem(.signedOut), id: id, ticket: ticket)
                return
            }
            guard current(id: id, ticket: ticket) else { return }
            do {
                pdfURL = try PayslipFileCopy.write(data, period: reviewed.summary.period, in: pdfFolder)
            } catch {
                pdfProblem = APIProblem(.unreachable)
            }
        case let .failure(problem):
            if [.signedOut, .denied, .updateRequired, .notFound].contains(problem.kind) {
                await refusedDetail(problem, id: id, ticket: ticket)
            } else {
                context.noteEmployeeProblem(problem)
                pdfProblem = problem
            }
        }
    }

    private func checkReviewed(_ reviewed: PayslipDetail, id: UUID, ticket: Int) async -> Bool {
        let result = await readDetail(id)
        guard current(id: id, ticket: ticket) else { return false }
        switch result {
        case let .success(current):
            guard current.summary.id == id else {
                await refusedDetail(APIProblem(.unreachable), id: id, ticket: ticket)
                return false
            }
            guard current == reviewed, detail.value == reviewed else {
                detail.replace(current)
                requiresPDFReview = true
                pdfProblem = APIProblem(.conflict)
                return false
            }
            return true
        case let .failure(problem):
            await refusedDetail(problem, id: id, ticket: ticket)
            return false
        }
    }

    private func refusedDetail(_ problem: APIProblem, id: UUID, ticket: Int) async {
        guard current(id: id, ticket: ticket) else { return }
        // A no-longer verifiable record cannot authorize a PDF or leave stale details on display.
        await detail.load(fresh: true) { .failure(problem) }
        guard current(id: id, ticket: ticket) else { return }
        pdfProblem = problem
        context.noteEmployeeProblem(problem)
    }

    private func current(id: UUID, ticket: Int) -> Bool {
        ticket == pdfTicket && detailID == id && !isBackgrounded && !Task.isCancelled
    }

    /// The temporary file exists only while it is being looked at, even if a response arrives late.
    public func removePDF() {
        pdfTicket += 1
        isOpeningPDF = false
        pdfURL = nil
        pdfProblem = nil
        requiresPDFReview = false
        PayslipFileCopy.remove(pdfFolder)
    }
}
