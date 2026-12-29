import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
private enum EmployeeModuleFixture {
    private static let features: Set<HRServerFeature> = [
        .home, .attendance, .correctionProof, .leave, .payslips, .payslipPDF, .documents, .uploads,
    ]
    private static let destinations: Set<HRSpaceDestination> = [
        .employee(.home), .employee(.attendance), .employee(.leave), .employee(.payslips),
        .employee(.documents), .employee(.requests), .employee(.me),
    ]

    struct Fixture {
        let user: SignedIn
        let context: HRFeatureContext
        let retirement: HRFeatureRetirement
        let pdf: PayslipPDFAvailability
    }

    static func fixture(
        _ person: PreviewPerson = .employee,
        refresh: @escaping @MainActor () async -> Void = {}
    ) async throws -> Fixture {
        let user = try await SignedIn(person, server: PreviewServer(enabling: features))
        let base = try await user.context(features: features, destinations: destinations)
        let authority = try #require(await user.session.authority(for: user.scope))
        let capabilities = HRWorkspaceAccess.capabilities(authority: authority, features: features)
        let retirement = HRFeatureRetirement()
        let pdf = PayslipPDFAvailability()
        pdf.publish(scope: base.scope, employeeID: base.employeeID, authorityRevision: 1, flag: true)
        let context = HRFeatureContext(
            scope: base.scope, api: base.api, space: .employee, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: destinations, features: features,
            capabilities: capabilities, language: .english, open: base.open, report: base.report,
            account: base.account, retirement: retirement, refreshConfiguration: refresh,
            payslipPDFAvailability: pdf
        )
        return Fixture(user: user, context: context, retirement: retirement, pdf: pdf)
    }

    static func selectedPayslip(_ context: HRFeatureContext) async throws -> (PayslipsModel, UUID) {
        let model = PayslipsModel(context: context)
        await model.load()
        let id = try #require(model.payslips.value?.first?.id)
        await model.loadDetail(id)
        return (model, id)
    }
}

@MainActor
@Suite("Current own Employee Space admission", .serialized)
struct EmployeeAdmissionLifecycleTests {
    @Test func allPersonalPagesStopAfterTheirOriginalLocalRetirement() async throws {
        let page = try await EmployeeModuleFixture.fixture()
        let home = EmployeeHomeModel(context: page.context)
        let leave = LeaveModel(context: page.context)
        let attendance = MyAttendanceModel(context: page.context)
        let documents = DocumentsModel(context: page.context, audience: .mine)
        let requests = MyRequestsModel(context: page.context)
        let (payslips, id) = try await EmployeeModuleFixture.selectedPayslip(page.context)
        await home.load()
        await leave.load()
        await attendance.load()
        await documents.load()
        await requests.load()
        let document = try #require(documents.rows.first)
        #expect(home.todayAttendance != nil && leave.requests.value != nil && requests.details.value != nil)
        page.retirement.retire()
        #expect(home.todayAttendance == nil && leave.requests.value == nil && requests.details.value == nil)
        #expect(attendance.corrections.value == nil && documents.documents.value == nil && payslips.detail.value == nil)
        let before = await page.user.server.requests
        await home.load()
        await leave.load()
        await leave.form.send()
        attendance.reason = "A sample correction"
        await attendance.send()
        await attendance.load()
        await documents.open(document)
        await documents.load()
        requests.detailsForm.value = "Sample request"
        await requests.detailsForm.send()
        await requests.load()
        await payslips.loadDetail(id)
        await payslips.openPDF(id)
        #expect(await page.user.server.requests == before)
    }

    @Test func personalDocumentCopyAndHybridUploadCapabilitiesStayInTheirOwnSpace() async throws {
        let page = try await EmployeeModuleFixture.fixture(.owner)
        #expect(page.context.may(.uploadEmployeeDocuments))
        let model = DocumentsModel(context: page.context, audience: .mine)
        let upload = DocumentUploadModel(context: page.context)
        #expect(upload.sizeLimit == DocumentUploadModel.ownLimit && !upload.kinds.contains(.contract))
        await model.load()
        let selected = try #require(model.rows.first)
        await model.open(selected)
        let file = try #require(model.preview.url)
        page.retirement.retire()
        #expect(model.preview.url == nil && !FileManager.default.fileExists(atPath: file.path))
        let before = await page.user.server.requests
        await model.open(selected)
        #expect(await page.user.server.requests == before)
    }

    @Test func retirementDuringProofConversionCannotSendOrFinishAFile() async throws {
        let page = try await EmployeeModuleFixture.fixture()
        let media = RetiringMedia(retirement: page.retirement)
        let model = MyAttendanceModel(context: page.context, media: media)
        await model.loadCorrections()
        let id = try #require(model.corrections.value?.first { $0.evidence?.missing.contains(.photo) == true }?.id)
        let proof = model.proof(for: id)
        let ticket = try #require(proof.beginSelection(.photo, source: .files))
        try #require(proof.claim(ticket))
        let file = try PrivateProofCopies.owner.store(Data([1]), extension: "jpg", for: ticket.files)
        let before = await page.user.server.requests
        await proof.choose(.success(file), for: ticket)
        #expect(!proof.isCurrentRequest && proof.phase == .idle)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        #expect(!PrivateProofCopies.owner.isCurrent(ticket.files))
        #expect(await page.user.server.requests == before)
    }
}

private struct RetiringMedia: ProofConverting {
    let retirement: HRFeatureRetirement
    func jpeg(at _: URL) async -> Result<Data, ProofFault> {
        await retirement.retire()
        return .success(Data([1]))
    }

    func mp4(at _: URL, using _: ProofFileLease) async -> Result<Data, ProofFault> {
        await retirement.retire()
        return .success(Data([1]))
    }
}

/// Same serialized suite as the existing process-wide payslip generation cleanup tests.
@MainActor
extension PayslipFileTests {
    @Test func exactPDF501RemainsLatchedAcrossANewPageUntilObservedOffThenOn() async throws {
        var refreshes = 0
        let page = try await EmployeeModuleFixture.fixture { refreshes += 1 }
        let (first, id) = try await EmployeeModuleFixture.selectedPayslip(page.context)
        await page.user.server.failNext("/pdf", .refused(status: 501, code: "not_available"))
        await first.openPDF(id)
        #expect(!first.canOpenPDF && first.pdfURL == nil && refreshes == 1)
        page.pdf.publish(
            scope: page.context.scope,
            employeeID: page.context.employeeID,
            authorityRevision: 1,
            flag: true
        )
        let (reopened, sameID) = try await EmployeeModuleFixture.selectedPayslip(page.context)
        #expect(id == sameID && !reopened.canOpenPDF)
        let before = await page.user.server.requests
        await reopened.openPDF(id)
        #expect(await page.user.server.requests == before)
        page.pdf.publish(
            scope: page.context.scope,
            employeeID: page.context.employeeID,
            authorityRevision: 1,
            flag: false
        )
        page.pdf.publish(
            scope: page.context.scope,
            employeeID: page.context.employeeID,
            authorityRevision: 1,
            flag: true
        )
        #expect(reopened.canRequestPDF && reopened.pdfURL == nil)
        await reopened.openPDF(id)
        #expect(reopened.pdfURL != nil)
        reopened.removePDF()
    }

    @Test func unrelated501DoesNotDeclareThePDFFeatureOff() async throws {
        let page = try await EmployeeModuleFixture.fixture()
        let (model, id) = try await EmployeeModuleFixture.selectedPayslip(page.context)
        await page.user.server.failNext("/pdf", .refused(status: 501, code: "service_unavailable"))
        await model.openPDF(id)
        #expect(model.canOpenPDF && model.pdfURL == nil && model.pdfProblem != nil)
        await model.openPDF(id)
        #expect(model.pdfURL != nil)
        model.removePDF()
    }

    @Test func actualPDFOffClosesOnlyTheAdmittedModelsPrivateCopy() async throws {
        let page = try await EmployeeModuleFixture.fixture()
        let other = try await EmployeeModuleFixture.fixture()
        let (model, id) = try await EmployeeModuleFixture.selectedPayslip(page.context)
        let (independent, otherID) = try await EmployeeModuleFixture.selectedPayslip(other.context)
        await model.openPDF(id)
        await independent.openPDF(otherID)
        let file = try #require(model.pdfURL)
        let otherFile = try #require(independent.pdfURL)
        page.pdf.publish(
            scope: page.context.scope,
            employeeID: page.context.employeeID,
            authorityRevision: 1,
            flag: false
        )
        #expect(!model.canOpenPDF && model.pdfURL == nil && !FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: otherFile.path))
        independent.removePDF()
    }

    @Test func latePDFBytesCannotPublishAfterTheSameWorkspaceFeatureTurnsOff() async throws {
        let page = try await EmployeeModuleFixture.fixture()
        var downloads = 0
        let model = PayslipsModel(context: page.context, readDetail: { id in
            await page.user.api.myPayslip(page.user.scope, id: id)
        }, readPDF: { _ in
            downloads += 1
            page.pdf.publish(
                scope: page.context.scope,
                employeeID: page.context.employeeID,
                authorityRevision: 1,
                flag: false
            )
            return .success(Data("%PDF-1.4 sample %%EOF".utf8))
        })
        await model.load()
        let id = try #require(model.payslips.value?.first?.id)
        await model.loadDetail(id)
        await model.openPDF(id)
        #expect(downloads == 1 && model.pdfURL == nil && !model.canOpenPDF && !model.isOpeningPDF)
        let before = await page.user.server.requests
        await model.openPDF(id)
        #expect(downloads == 1)
        #expect(await page.user.server.requests == before)
    }
}
