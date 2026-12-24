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
    /// One fixed place, so a file left behind by a closed page is found and removed later.
    private let pdfFolder = FileManager.default.temporaryDirectory.appendingPathComponent("payslip-preview")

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

    public func openPDF(_ id: UUID, fetch: @escaping PayslipFileFetch = PayslipFile.download) async {
        guard canOpenPDF, !isOpeningPDF else { return }
        isOpeningPDF = true
        pdfProblem = nil
        defer { isOpeningPDF = false }
        switch await context.api.myPayslipPDF(context.scope, id: id, fetch: fetch) {
        case let .success(data):
            do {
                pdfURL = try store(data)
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
        pdfURL = nil
        try? FileManager.default.removeItem(at: pdfFolder)
    }

    private func store(_ data: Data) throws -> URL {
        removePDF()
        try FileManager.default.createDirectory(at: pdfFolder, withIntermediateDirectories: true)
        let file = pdfFolder.appendingPathComponent("payslip.pdf")
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        return file
    }
}
