import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

/// Put the real generated PDF result behind a deterministic barrier to exercise a stale response.
@MainActor
private final class BillingPDFGate {
    private var release: CheckedContinuation<Void, Never>?
    private var finished = false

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
    private func setup(gate: BillingPDFGate? = nil) async throws -> (SignedIn, BillingModel) {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: [.billing]))
        let context = try await signedIn.context(features: [.billing], destinations: [.management(.settings)])
        let model = BillingModel(context: context) { id in
            let result = await signedIn.api.billingInvoicePDF(signedIn.scope, id: id)
            if let gate { await gate.hold() }
            return result
        }
        await model.load()
        return (signedIn, model)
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
                features: features, destinations: destinations ? [.management(.settings)] : []
            )
            let model = BillingModel(context: context)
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
