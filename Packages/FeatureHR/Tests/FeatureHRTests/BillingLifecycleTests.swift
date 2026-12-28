@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

/// Put the real generated PDF result behind a deterministic barrier to exercise a stale response.
@MainActor
final class BillingPDFGate {
    private var release: CheckedContinuation<Void, Never>?
    private var finished = false
    private var armed = false

    func arm() { armed = true }

    func holdIfArmed() async {
        if armed {
            armed = false
            await hold()
        }
    }

    func hold() async {
        if !finished, !Task.isCancelled {
            await withCheckedContinuation { release = $0 }
        }
    }

    func waitForArrival() async -> Bool {
        for _ in 0 ..< 400 {
            if release != nil {
                return true
            }
            do {
                try await Task.sleep(for: .milliseconds(25))
            } catch {
                return false
            }
        }
        return false
    }

    func finish() {
        finished = true
        release?.resume()
        release = nil
    }
}

@MainActor
@Suite("Billing read scope and private invoice lifecycle")
struct BillingLifecycleTests {
    private struct Fixture {
        let signedIn: SignedIn
        let context: HRFeatureContext
        let admission: BillingAdmission
        let read: BillingReadAccess
    }

    private func fixture() async throws -> Fixture {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: [.billing]))
        let context = try await signedIn.context(
            features: [.billing], destinations: [.management(.settings)], space: .management
        )
        let admission = BillingAdmission(scope: context.scope, authorityRevision: 0) { true }
        let read = signedIn.api.billingReadAccess(context.scope) { admission.isCurrent }
        return Fixture(signedIn: signedIn, context: context, admission: admission, read: read)
    }

    private func setup(gate: BillingPDFGate? = nil) async throws -> (SignedIn, BillingModel) {
        let fixture = try await fixture()
        let access = fixture.read
        let read = BillingReadAccess(
            summary: access.summary, invoices: access.invoices, pdf: { id, rowIsCurrent in
                let result = await access.pdf(id, rowIsCurrent)
                if let gate { await gate.hold() }
                return result
            }, scopeIsCurrent: access.scopeIsCurrent
        )
        let model = BillingModel(context: fixture.context, admission: fixture.admission, read: read)
        await model.load()
        return (fixture.signedIn, model)
    }

    private func pdfCalls(_ me: SignedIn) async -> [String] {
        await me.server.requests.filter { $0.hasPrefix("GET /v1/billing/invoices/") && $0.hasSuffix("/pdf") }
    }

    @Test func disabledFeatureOrUnadmittedSettingsNeverReadsBilling() async throws {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: [.billing]))
        for (features, destinations) in [
            (Set<HRServerFeature>(), true), (Set([HRServerFeature.billing]), false),
        ] {
            let context = try await signedIn.context(
                features: features, destinations: destinations ? [.management(.settings)] : [], space: .management
            )
            let admission = BillingAdmission(scope: context.scope, authorityRevision: 0) { true }
            let model = BillingModel(context: context, admission: admission)
            await model.load()
            #expect(model.summary.value == nil && model.invoices.value == nil)
            #expect(model.invoices.problem?.kind == .notAvailable)
        }
        #expect(await signedIn.server.requests.allSatisfy { !$0.contains("/billing/") })
    }

    @Test func onlyAnExactLoadedInvoiceWithAPDFCanBeOpened() async throws {
        let (signedIn, model) = try await setup()
        let first = try #require(model.invoices.value)
        let noPDF = try #require(first.invoices.first { !$0.hasPDF })
        let later = try await signedIn.api.billingInvoices(signedIn.scope, offset: 24).get()
        let notShown = try #require(later.invoices.first { $0.hasPDF })
        await model.open(noPDF)
        await model.open(notShown)
        #expect(model.previewURL == nil)
        #expect(await pdfCalls(signedIn).isEmpty)
        await model.loadMore()
        #expect(model.canOpen(notShown))
        await model.open(notShown)
        let file = try #require(model.previewURL)
        #expect(model.presentedID == notShown.id)
        #expect(file.lastPathComponent == "invoice.pdf")
        let bytes = try Data(contentsOf: file)
        #expect(bytes.starts(with: Data("%PDF-".utf8)))
        #expect(bytes.suffix(1024).range(of: Data("%%EOF".utf8)) != nil)
        #expect(await pdfCalls(signedIn) == ["GET /v1/billing/invoices/\(notShown.id.uuidString.lowercased())/pdf"])
        model.previewURL = nil
        #expect(model.presentedID == nil && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func retryTargetsTheSameCurrentInvoiceAndDoesNotWriteAnythingElse() async throws {
        let (signedIn, model) = try await setup()
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        await signedIn.server.failNext("/pdf", .offline)
        await model.open(invoice)
        #expect(model.previewURL == nil && model.retryableInvoice == invoice)
        let retry = try #require(model.retryableInvoice)
        await model.open(retry)
        let file = try #require(model.previewURL)
        let calls = await pdfCalls(signedIn)
        #expect(calls.count == 2 && Set(calls).count == 1)
        #expect(await signedIn.server.requests.allSatisfy { $0.hasPrefix("GET ") || $0.contains("/auth/") })
        model.closePreview()
        #expect(!FileManager.default.fileExists(atPath: file.path) && model.presentedID == nil)
    }

    @Test func missingPDFRequiresARefreshedListInsteadOfRepeatedOldRequests() async throws {
        let (signedIn, model) = try await setup()
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        await signedIn.server.failNext("/pdf", .refused(status: 404, code: "not_found"))
        await model.open(invoice)
        #expect(model.openProblem?.kind == .notFound && model.previewURL == nil)
        #expect(!model.canOpen(invoice) && model.retryableInvoice == nil)
        await model.open(invoice)
        #expect(await pdfCalls(signedIn).count == 1)
        await model.load()
        let refreshed = try #require(model.invoices.value?.invoices.first { $0.id == invoice.id })
        #expect(model.canOpen(refreshed))
        await model.open(refreshed)
        #expect(model.previewURL != nil)
        #expect(await pdfCalls(signedIn).count == 2)
        model.closePreview()
    }

    @Test func losingBillingAccessDuringPaginationClosesTheExistingPrivatePreviewAndBothReads() async throws {
        let (signedIn, model) = try await setup()
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        await model.open(invoice)
        let file = try #require(model.previewURL)
        await signedIn.server.setReach("settings", "none", for: .owner)
        await model.loadMore()
        #expect(model.previewURL == nil && model.presentedID == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(model.summary.value == nil && model.invoices.value == nil)
        #expect(model.invoices.problem?.kind == .denied && model.summary.problem?.kind == .denied)
        await model.open(invoice)
        #expect(await pdfCalls(signedIn).count == 1)
    }

    @Test func aDeniedPDFClearsBillingEvenWhenTheInvoiceWasPreviouslyListed() async throws {
        let (signedIn, model) = try await setup()
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        await signedIn.server.setReach("settings", "none", for: .owner)
        await model.open(invoice)
        #expect(model.previewURL == nil && model.summary.value == nil && model.invoices.value == nil)
        #expect(model.invoices.problem?.kind == .denied)
    }

    @Test func latePDFCannotPresentAfterRefreshingItsInvoiceHistory() async throws {
        let gate = BillingPDFGate()
        let (_, model) = try await setup(gate: gate)
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        try #require(model.canOpen(invoice))
        let opening = Task { await model.open(invoice) }
        defer {
            gate.finish()
            opening.cancel()
        }
        try #require(await gate.waitForArrival())
        await model.load()
        gate.finish()
        await opening.value
        #expect(model.previewURL == nil && model.openingID == nil && model.presentedID == nil)
    }

    @Test func latePDFCannotPresentAfterSignOut() async throws {
        let gate = BillingPDFGate()
        let (signedIn, model) = try await setup(gate: gate)
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        try #require(model.canOpen(invoice))
        let opening = Task { await model.open(invoice) }
        defer {
            gate.finish()
            opening.cancel()
        }
        try #require(await gate.waitForArrival())
        _ = await signedIn.session.signOut()
        gate.finish()
        await opening.value
        #expect(model.previewURL == nil && model.invoices.value == nil && model.summary.value == nil)
        #expect(model.invoices.problem?.kind == .signedOut)
    }

    @Test func cancellingTheOpeningDropsItsLateResponseWithoutChangingTheList() async throws {
        let gate = BillingPDFGate()
        let (_, model) = try await setup(gate: gate)
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        try #require(model.canOpen(invoice))
        let opening = Task { await model.open(invoice) }
        defer {
            gate.finish()
            opening.cancel()
        }
        try #require(await gate.waitForArrival())
        model.cancelOpening()
        gate.finish()
        await opening.value
        #expect(model.previewURL == nil && model.openingID == nil && model.canOpen(invoice))
    }

    @Test func backgroundRetirementDiscardsCopyAndRequiresFreshAuthorizedReads() async throws {
        let (signedIn, model) = try await setup()
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        await model.open(invoice)
        let file = try #require(model.previewURL)
        model.retireDisplay()
        #expect(model.previewURL == nil && model.invoices.value == nil && model.summary.value == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(!model.canOpen(invoice))
        await signedIn.server.setReach("settings", "none", for: .owner)
        await model.load()
        #expect(model.invoices.value == nil && model.summary.value == nil)
        #expect(model.invoices.problem?.kind == .denied)
    }

    @Test func duplicateOnlyPageConsumesItsServerOffsetAndDoesNotHideOlderInvoices() async throws {
        let (signedIn, model) = try await setup()
        let first = try #require(model.invoices.value)
        let older = try await signedIn.api.billingInvoices(signedIn.scope, offset: 24).get()
        #expect(first.invoices.count == 24 && first.nextOffset == 24)
        let repeated = BillingPagination.append(
            BillingInvoicePage(invoices: Array(first.invoices.prefix(4)), nextOffset: 48), to: first
        )
        #expect(repeated.invoices.count == 24 && repeated.hasMore && repeated.nextOffset == 48)
        let empty = BillingPagination.append(BillingInvoicePage(invoices: [], nextOffset: 72), to: repeated)
        #expect(empty.invoices.count == 24 && empty.hasMore && empty.nextOffset == 72)
        // The final two visible rows can follow several partially mapped raw slices.
        let complete = BillingPagination.append(older, to: empty)
        #expect(complete.invoices.count == 26 && !complete.hasMore && complete.nextOffset == nil)
    }
}

extension BillingLifecycleTests {
    @Test func withdrawalWhilePDFIsHeldRetiresEveryProtectedValueAndStopsTheOldLease() async throws {
        let fixture = try await fixture()
        let gate = BillingPDFGate()
        let access = fixture.read
        let read = BillingReadAccess(
            summary: access.summary, invoices: access.invoices, pdf: { id, rowIsCurrent in
                let result = await access.pdf(id, rowIsCurrent)
                await gate.hold()
                return result
            }, scopeIsCurrent: access.scopeIsCurrent
        )
        let model = BillingModel(context: fixture.context, admission: fixture.admission, read: read)
        await model.load()
        let invoice = try #require(model.invoices.value?.invoices.first { $0.hasPDF })
        let opening = Task { await model.open(invoice) }
        defer {
            gate.finish()
            opening.cancel()
        }
        try #require(await gate.waitForArrival())
        fixture.admission.retire()
        #expect(model.summary.value == nil && model.invoices.value == nil && model.openingID == nil)
        #expect(model.previewURL == nil && !model.canOpen(invoice))
        gate.finish()
        await opening.value
        #expect(model.previewURL == nil && model.presentedID == nil)
        let before = await fixture.signedIn.server.requests
        await model.open(invoice)
        await model.load()
        await model.loadMore()
        #expect(await fixture.signedIn.server.requests == before)
        #expect(model.summary.value == nil && model.invoices.value == nil && model.previewURL == nil)
    }

    @Test func withdrawalWhileSummaryIsHeldCannotPublishEitherRead() async throws {
        let fixture = try await fixture()
        let gate = BillingPDFGate()
        let access = fixture.read
        let read = BillingReadAccess(
            summary: {
                let result = await access.summary()
                await gate.hold()
                return result
            }, invoices: access.invoices, pdf: access.pdf, scopeIsCurrent: access.scopeIsCurrent
        )
        let model = BillingModel(context: fixture.context, admission: fixture.admission, read: read)
        let loading = Task { await model.load() }
        defer {
            gate.finish()
            loading.cancel()
        }
        try #require(await gate.waitForArrival())
        fixture.admission.retire()
        #expect(!model.isRefreshing && model.summary.value == nil && model.invoices.value == nil)
        gate.finish()
        await loading.value
        #expect(!model.isRefreshing && model.summary.value == nil && model.invoices.value == nil)
    }

    private func changingStatus(_ invoice: BillingInvoice) -> BillingInvoice {
        BillingInvoice(
            id: invoice.id, number: invoice.number, status: "paid", currency: invoice.currency,
            subtotal: invoice.subtotal, discount: invoice.discount, tax: invoice.tax, total: invoice.total,
            periodStartDay: invoice.periodStartDay, periodEndDay: invoice.periodEndDay, issuedDay: invoice.issuedDay,
            dueDay: invoice.dueDay, paidDay: invoice.paidDay, memo: invoice.memo, hasPDF: invoice.hasPDF
        )
    }

    @Test func aDuplicateChangedRowDuringTheScopeCheckNeverDispatchesTheOldPDF() async throws {
        let fixture = try await fixture()
        let access = fixture.read
        let gate = BillingPDFGate()
        let initial = try await access.invoices(0).get()
        let invoice = try #require(initial.invoices.first { $0.hasPDF && $0.status == "open" })
        let changed = changingStatus(invoice)
        #expect(changed != invoice && changed.id == invoice.id)
        let read = BillingReadAccess(
            summary: access.summary, invoices: { offset in
                if offset == 24 {
                    return .success(BillingInvoicePage(invoices: [changed], nextOffset: nil))
                }
                return await access.invoices(offset)
            }, pdf: access.pdf, scopeIsCurrent: {
                await gate.holdIfArmed()
                return await access.scopeIsCurrent()
            }
        )
        let model = BillingModel(context: fixture.context, admission: fixture.admission, read: read)
        await model.load()
        // The initial generated fixture's timestamps may advance; use its exact currently shown row.
        let shown = try #require(model.invoices.value?.invoices.first { $0.id == invoice.id })
        #expect(model.canOpen(shown))
        gate.arm()
        let opening = Task { await model.open(shown) }
        defer {
            gate.finish()
            opening.cancel()
        }
        try #require(await gate.waitForArrival())
        await model.loadMore()
        #expect(model.invoices.value?.invoices.first { $0.id == changed.id } == changed)
        gate.finish()
        await opening.value
        #expect(await pdfCalls(fixture.signedIn).isEmpty)
        #expect(model.previewURL == nil && model.openProblem?.kind == .notFound)
        #expect(!model.canOpen(shown) && model.canOpen(changed))
    }
}
