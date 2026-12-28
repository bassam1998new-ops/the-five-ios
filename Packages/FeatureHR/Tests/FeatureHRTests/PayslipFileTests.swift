import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("The payslip file", .serialized)
@MainActor
struct PayslipFileTests {
    private struct Opened {
        let server: PreviewServer
        let model: PayslipsModel
        let id: UUID
    }

    private func open(_ features: Set<HRServerFeature>) async throws -> Opened {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: features))
        let model = try await PayslipsModel(context: me.context(features: features))
        await model.load()
        let id = try #require(model.payslips.value?.first?.id)
        await model.loadDetail(id)
        return Opened(server: me.server, model: model, id: id)
    }

    @Test func theFileIsKeptOnlyWhileItIsOpen() async throws {
        let page = try await open([.payslips, .payslipPDF])
        let model = page.model
        #expect(model.canOpenPDF)
        await model.openPDF(page.id)
        let file = try #require(model.pdfURL)
        #expect(file.lastPathComponent == "payslip-\(model.detail.value?.summary.period ?? "").pdf")
        #expect(try Data(contentsOf: file).starts(with: Data("%PDF".utf8)))

        model.removePDF()
        #expect(model.pdfURL == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func nothingIsOfferedWhileTheServerHasItOff() async throws {
        #expect(try await !open([.payslips]).model.canOpenPDF)
    }

    @Test func aRefusalIsShownAndNothingIsWritten() async throws {
        let page = try await open([.payslips, .payslipPDF])
        await page.server.failNext("/pdf", .refused(status: 503, code: "service_unavailable"))
        await page.model.openPDF(page.id)
        #expect(page.model.pdfURL == nil)
        #expect(page.model.pdfProblem != nil)
        #expect(!FileManager.default.fileExists(atPath: PayslipFileCopy.folder.path))
    }
}
