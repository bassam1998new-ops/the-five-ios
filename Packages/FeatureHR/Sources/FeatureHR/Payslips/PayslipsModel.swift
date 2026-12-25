import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
public final class PayslipsModel {
    public let context: HRFeatureContext
    public let payslips = LiveLoad<[PayslipSummary]>()
    public let detail = LiveLoad<PayslipDetail>()
    public private(set) var pdfProblem: APIProblem?
    public private(set) var isOpeningPDF = false
    public var pdfURL: URL?
    @ObservationIgnored private var detailID: UUID?
    /// Moves on when the file is removed, so an answer for a page already left is not written.
    @ObservationIgnored private var pdfTicket = 0

    public init(context: HRFeatureContext) {
        self.context = context
    }

    public var canOpenPDF: Bool {
        context.features.contains("payslip_pdf")
    }

    public func load() async {
        if pdfURL == nil {
            removePDF()
        }
        await context.noteEmployeeProblem(payslips.load { await context.api.myPayslips(context.scope) })
    }

    public func loadDetail(_ id: UUID) async {
        let fresh = detailID != id
        detailID = id
        await context.noteEmployeeProblem(
            detail.load(fresh: fresh) { await context.api.myPayslip(context.scope, id: id) }
        )
    }

    public func openPDF(_ id: UUID) async {
        guard !isOpeningPDF, let summary = detail.value?.summary, summary.id == id else { return }
        removePDF()
        let ticket = pdfTicket
        isOpeningPDF = true
        defer { isOpeningPDF = false }
        let result = await context.api.myPayslipPDF(context.scope, id: id)
        guard ticket == pdfTicket else { return }
        switch result {
        case let .success(data):
            do {
                pdfURL = try PayslipFileCopy.write(data, period: summary.period)
            } catch {
                pdfProblem = APIProblem(.unreachable)
            }
        case let .failure(problem):
            context.noteEmployeeProblem(problem)
            pdfProblem = problem
        }
    }

    /// The file exists only while it is being looked at.
    public func removePDF() {
        pdfTicket += 1
        pdfURL = nil
        pdfProblem = nil
        PayslipFileCopy.remove()
    }
}
