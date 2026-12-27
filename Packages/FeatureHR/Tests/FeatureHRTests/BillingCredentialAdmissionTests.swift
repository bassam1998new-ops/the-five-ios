import CoreAuth
@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

/// Real preview authority/credentials, with just the next authorization result held after capture.
private struct BillingHeldAuthorization: SessionAuthorizationProviding {
    let base: AuthSession
    let gate: BillingPDFGate

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        let credential = try await base.authorizedCredential(for: scope)
        await gate.holdIfArmed()
        return credential
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        try await base.refreshCredential(after: rejected)
    }

    func isCurrent(_ scope: SessionScope) async -> Bool { await base.isCurrent(scope) }

    func owns(_ scope: SessionScope) async -> Bool { await base.owns(scope) }

    func prepareRead(for scope: SessionScope) async -> Bool { await base.prepareRead(for: scope) }

    func rejectCredential(_ rejected: SessionCredential) async { await base.rejectCredential(rejected) }
}

@MainActor
@Suite("Billing PDF admission through generated credential preparation")
struct BillingCredentialAdmissionTests {
    private func changed(_ invoice: BillingInvoice, removePDF: Bool) -> BillingInvoice {
        BillingInvoice(
            id: invoice.id, number: invoice.number, status: "paid", currency: invoice.currency,
            subtotal: invoice.subtotal, discount: invoice.discount, tax: invoice.tax, total: invoice.total,
            periodStartDay: invoice.periodStartDay, periodEndDay: invoice.periodEndDay, issuedDay: invoice.issuedDay,
            dueDay: invoice.dueDay, paidDay: invoice.paidDay, memo: invoice.memo, hasPDF: !removePDF
        )
    }

    @Test(arguments: [false, true])
    func paginationReplacingTheRowWhileItsPDFWaitsForCredentialSendsNoPDF(removePDF: Bool) async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: [.billing]))
        let context = try await me.context(
            features: [.billing], destinations: [.management(.settings)], space: .management
        )
        let admission = BillingAdmission(scope: context.scope, authorityRevision: 0) { true }
        let gate = BillingPDFGate()
        let connection = try #require(ServerConnection.preview(me.server))
        let api = connection.api(authorization: BillingHeldAuthorization(base: me.session, gate: gate))
        let access = api.billingReadAccess(context.scope) { admission.isCurrent }
        let first = try await access.invoices(0).get()
        let invoice = try #require(first.invoices.first { $0.hasPDF && $0.status == "open" })
        let updated = changed(invoice, removePDF: removePDF)
        let read = BillingReadAccess(
            summary: access.summary, invoices: { offset in
                if offset == 24 {
                    return .success(BillingInvoicePage(invoices: [updated], nextOffset: nil))
                }
                return await access.invoices(offset)
            }, pdf: access.pdf, scopeIsCurrent: access.scopeIsCurrent
        )
        let model = BillingModel(context: context, admission: admission, read: read)
        await model.load()
        let shown = try #require(model.invoices.value?.invoices.first { $0.id == invoice.id })
        #expect(model.canOpen(shown))
        gate.arm()
        let opening = Task { await model.open(shown) }
        defer {
            gate.finish()
            opening.cancel()
        }
        try #require(await gate.waitForArrival())
        // The real generated PDF request is inside authorization, before its actual transport.
        #expect(model.openingID == shown.id)
        await model.loadMore()
        #expect(model.invoices.value?.invoices.first { $0.id == updated.id } == updated)
        gate.finish()
        await opening.value
        #expect(await me.server.requests.allSatisfy { !$0.hasSuffix("/pdf") })
        #expect(model.previewURL == nil && model.openProblem?.kind == .notFound)
        #expect(!model.canOpen(shown) && model.canOpen(updated) == !removePDF)
        #expect(await me.session.owns(me.scope) && admission.isCurrent)
    }


    private func pageContext(
        _ base: HRFeatureContext, api: LiveAPI, retirement: HRFeatureRetirement
    ) -> HRFeatureContext {
        HRFeatureContext(
            scope: base.scope, api: api, space: base.space, organizationName: base.organizationName,
            employeeID: base.employeeID, destinations: base.destinations, features: base.features,
            language: base.language, open: { _ in }, report: { _ in }, account: base.account,
            retirement: retirement
        )
    }

    @Test func retiringSettingsWhileHistoryWaitsForCredentialScrubsOnlyTheOriginalPage() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: [.billing]))
        let base = try await me.context(
            features: [.billing], destinations: [.management(.settings)], space: .management
        )
        let admission = BillingAdmission(scope: base.scope, authorityRevision: 0) { true }
        let gate = BillingPDFGate()
        let connection = try #require(ServerConnection.preview(me.server))
        let api = connection.api(authorization: BillingHeldAuthorization(base: me.session, gate: gate))
        let oldPage = HRFeatureRetirement()
        let original = BillingModel(context: pageContext(base, api: api, retirement: oldPage), admission: admission)
        await original.load()
        let invoice = try #require(original.invoices.value?.invoices.first { $0.hasPDF })
        await original.open(invoice)
        let file = try #require(original.previewURL)
        let oldSummary = original.summary
        let oldHistory = original.invoices
        #expect(FileManager.default.fileExists(atPath: file.path) && oldHistory.value?.hasMore == true)

        gate.arm()
        let loading = Task { await original.loadMore() }
        defer {
            gate.finish()
            loading.cancel()
        }
        try #require(await gate.waitForArrival())
        let before = await me.server.requests
        // Same signed-in Management workspace, but the original Settings route has gone away.
        oldPage.retire()
        #expect(admission.isCurrent && oldSummary.value == nil && oldHistory.value == nil)
        #expect(original.previewURL == nil && !FileManager.default.fileExists(atPath: file.path))
        gate.finish()
        await loading.value
        #expect(await me.server.requests == before)

        let replacementPage = HRFeatureRetirement()
        let replacement = BillingModel(
            context: pageContext(base, api: api, retirement: replacementPage), admission: admission
        )
        await replacement.load()
        #expect(replacement.summary.value != nil && replacement.invoices.value != nil)
        let returned = await me.server.requests
        await original.open(invoice)
        await original.load()
        await original.loadMore()
        #expect(await me.server.requests == returned)
        #expect(admission.isCurrent && replacement.summary.value != nil && replacement.invoices.value != nil)
        #expect(original.summary.value == nil && original.invoices.value == nil)
        replacementPage.retire()
    }

}
