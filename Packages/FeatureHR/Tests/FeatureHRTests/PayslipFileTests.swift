import CoreContracts
@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("The payslip file", .serialized)
@MainActor
struct PayslipFileTests {
    private struct Opened {
        let signedIn: SignedIn
        let model: PayslipsModel
        let id: UUID
    }

    private func open(
        _ features: Set<HRServerFeature> = [.payslips, .payslipPDF], probe: ReviewProbe? = nil, older: Bool = false
    ) async throws -> Opened {
        let me = try await SignedIn(.employee, server: PreviewServer(enabling: features))
        let context = try await me.context(features: features, destinations: [.employee(.payslips)])
        let model: PayslipsModel
        if let probe {
            model = PayslipsModel(
                context: context,
                readDetail: { id in await probe.detail(id, me: me) },
                readPDF: { id in await probe.pdf(id, me: me) }
            )
            probe.model = model
        } else {
            model = PayslipsModel(context: context)
        }
        await model.load()
        let items = try #require(model.payslips.value)
        let id = try #require((older ? items.last : items.first)?.id)
        await model.loadDetail(id)
        return Opened(signedIn: me, model: model, id: id)
    }

    @Test func theFileIsKeptOnlyWhileItIsOpenAndBothDetailsWereChecked() async throws {
        let page = try await open()
        let model = page.model
        #expect(model.canOpenPDF)
        let before = await page.signedIn.server.requests.count
        await model.openPDF(page.id)
        let file = try #require(model.pdfURL)
        #expect(file.lastPathComponent == "payslip-\(model.detail.value?.summary.period ?? "").pdf")
        #expect(try Data(contentsOf: file).starts(with: Data("%PDF-".utf8)))
        let path = "GET /v1/payslips/me/\(page.id.uuidString.lowercased())"
        #expect(await Array(page.signedIn.server.requests.dropFirst(before)) == [path, "\(path)/pdf", path])
        model.removePDF()
        #expect(model.pdfURL == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aPreviouslyPaidItemUsesItsOwnStableIssuedRecord() async throws {
        let page = try await open(older: true)
        let reviewed = try #require(page.model.detail.value)
        #expect(reviewed.summary.paidAt != nil)
        await page.model.openPDF(page.id)
        #expect(page.model.detail.value == reviewed && page.model.pdfURL != nil)
        page.model.removePDF()
    }

    @Test func featureOffMeansEvenADirectOpenCannotAskForThePDF() async throws {
        let page = try await open([.payslips])
        #expect(!page.model.canOpenPDF)
        let before = await page.signedIn.server.requests
        await page.model.openPDF(page.id)
        #expect(await page.signedIn.server.requests == before)
        #expect(page.model.pdfURL == nil)
    }

    @Test func unlinkedOrMissingPersonalGrantCannotReadAnIssuedPayslip() async throws {
        let page = try await open()
        let features: Set<HRServerFeature> = [.payslips, .payslipPDF]
        let noGrant = try await PayslipsModel(context: page.signedIn.context(features: features))
        let before = await page.signedIn.server.requests
        await noGrant.load()
        await noGrant.loadDetail(page.id)
        await noGrant.openPDF(page.id)
        #expect(!noGrant.canOpenPDF && noGrant.payslips.value == nil && noGrant.detail.value == nil)
        #expect(await page.signedIn.server.requests == before)

        let limited = try await SignedIn(.office)
        let limitedContext = try await limited.context(
            features: features,
            destinations: [.employee(.home), .employee(.me)]
        )
        let limitedModel = PayslipsModel(context: limitedContext)
        let limitedBefore = await limited.server.requests
        await limitedModel.load()
        await limitedModel.loadDetail(page.id)
        await limitedModel.openPDF(page.id)
        #expect(!limitedModel.canOpenPDF && limitedModel.detail.value == nil)
        #expect(await limited.server.requests == limitedBefore)
    }

    @Test func aRefusalIsShownAndNothingIsWritten() async throws {
        let page = try await open()
        await page.signedIn.server.failNext("/pdf", .refused(status: 503, code: "service_unavailable"))
        await page.model.openPDF(page.id)
        #expect(page.model.pdfURL == nil)
        #expect(page.model.pdfProblem != nil)
    }

    @Test func revokedCurrentDetailCannotAuthorizeAPDFRequest() async throws {
        let page = try await open()
        let path = "/v1/payslips/me/\(page.id.uuidString.lowercased())"
        await page.signedIn.server.failNext(path, .refused(status: 403, code: "forbidden"))
        let before = await page.signedIn.server.requests.count
        await page.model.openPDF(page.id)
        #expect(page.model.pdfURL == nil && page.model.detail.value == nil && page.model.pdfProblem?.kind == .denied)
        #expect(await Array(page.signedIn.server.requests.dropFirst(before)) == ["GET \(path)"])
    }

    @Test func aPDFRefusalThatRetiresTheIssuedItemClearsItsDetail() async throws {
        let page = try await open()
        await page.signedIn.server.failNext("/pdf", .refused(status: 404, code: "not_found"))
        await page.model.openPDF(page.id)
        #expect(page.model.pdfURL == nil && page.model.detail.value == nil)
        #expect(page.model.pdfProblem?.kind == .notFound)
    }

    @Test(arguments: [2, 3])
    func changedDetailRequiresExplicitReviewBeforeOrAfterDownload(changeAt: Int) async throws {
        let probe = ReviewProbe(changeAt: changeAt)
        let page = try await open(probe: probe)
        let original = try #require(page.model.detail.value)
        await page.model.openPDF(page.id)
        #expect(page.model.pdfURL == nil && page.model.requiresPDFReview)
        #expect(page.model.detail.value?.summary.id == original.summary.id)
        #expect(page.model.detail.value?.companyName == "Updated sample company")
        #expect(probe.pdfReads == (changeAt == 2 ? 0 : 1))
        await page.model.openPDF(page.id)
        let file = try #require(page.model.pdfURL)
        #expect(!page.model.requiresPDFReview && FileManager.default.fileExists(atPath: file.path))
        page.model.removePDF()
    }

    @Test func aClosedPreviewOrRetiredSessionCannotWriteTheLateResponse() async throws {
        let closing = ReviewProbe(closeDuringPDF: true)
        let closed = try await open(probe: closing)
        await closed.model.openPDF(closed.id)
        #expect(closing.pdfReads == 1 && closed.model.pdfURL == nil && !closed.model.isOpeningPDF)

        let retiring = ReviewProbe(retireDuringPDF: true)
        let retired = try await open(probe: retiring)
        await retired.model.openPDF(retired.id)
        #expect(retiring.pdfReads == 1 && retired.model.pdfURL == nil && retired.model.detail.value == nil)
        #expect(await retired.signedIn.api.payslipScopeIsCurrent(retired.signedIn.scope) == false)
    }

    @Test func closingOnePreviewDoesNotRemoveAnotherAndGlobalCleanupRetiresOldFolders() async throws {
        let first = try await open()
        let second = try await open()
        await first.model.openPDF(first.id)
        await second.model.openPDF(second.id)
        let one = try #require(first.model.pdfURL)
        let two = try #require(second.model.pdfURL)
        #expect(one != two)
        first.model.removePDF()
        #expect(!FileManager.default.fileExists(atPath: one.path))
        #expect(FileManager.default.fileExists(atPath: two.path))
        second.model.removePDF()

        let old = PayslipFileCopy.folder()
        PayslipFileCopy.remove()
        #expect(throws: CocoaError.self) {
            try PayslipFileCopy.write(Data("synthetic".utf8), period: "2026-12", in: old)
        }
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }
}

/// Uses the real typed fixture, changing only the detail response as if another operation updated it.
@MainActor
private final class ReviewProbe {
    weak var model: PayslipsModel?
    let changeAt: Int?
    let closeDuringPDF: Bool
    let retireDuringPDF: Bool
    private var detailReads = 0
    private(set) var pdfReads = 0

    init(changeAt: Int? = nil, closeDuringPDF: Bool = false, retireDuringPDF: Bool = false) {
        self.changeAt = changeAt
        self.closeDuringPDF = closeDuringPDF
        self.retireDuringPDF = retireDuringPDF
    }

    func detail(_ id: UUID, me: SignedIn) async -> Result<PayslipDetail, APIProblem> {
        detailReads += 1
        let result = await me.api.myPayslip(me.scope, id: id)
        guard let changeAt, detailReads >= changeAt, case let .success(value) = result else { return result }
        return .success(PayslipDetail(
            summary: value.summary, employeeName: value.employeeName, companyName: "Updated sample company",
            paymentMethod: value.paymentMethod, account: value.account, earnings: value.earnings,
            deductions: value.deductions, totalEarnings: value.totalEarnings, totalDeductions: value.totalDeductions
        ))
    }

    func pdf(_ id: UUID, me: SignedIn) async -> Result<Data, APIProblem> {
        pdfReads += 1
        let result = await me.api.myPayslipPDF(me.scope, id: id)
        if closeDuringPDF { model?.removePDF() }
        if retireDuringPDF { await me.session.signOut() }
        return result
    }
}
