import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@Suite("My requests")
@MainActor
struct MyRequestsTests {
    private func open(_ server: PreviewServer = PreviewServer(enabling: [.uploads])) async throws -> MyRequestsModel {
        let me = try await SignedIn(.employee, server: server)
        let page = try await MyRequestsModel(context: me.context(
            features: [.uploads],
            destinations: [.employee(.requests)]
        ))
        await page.load()
        return page
    }

    @Test func aChangeOfDetailsIsSentOnceAndCanBeCancelled() async throws {
        let server = PreviewServer(enabling: [.uploads])
        let page = try await open(server)
        #expect(page.details.value?.map(\.status) == [.declined])
        let form = page.detailsForm
        form.value = "  "
        #expect(form.draft == nil)
        form.value = " 0100 000 0000 "
        await server.failNext("/requests/details", .answerLost)
        await form.send()
        #expect(form.write.unconfirmedDraft != nil)
        form.compose()
        #expect(form.value == " 0100 000 0000 ", "what is being checked stays")
        await form.write.retry()
        #expect(form.write.isSaved)
        let keys = await server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        await page.loadDetails()
        let sent = try #require(page.details.value?.first)
        #expect(sent.value == "0100 000 0000" && sent.status == .pending)
        await page.cancel(sent)
        #expect(page.details.value?.first?.status == .cancelled)
        #expect(page.details.value?.first?.canCancel == false)
    }

    @Test func aStayIsSentWithItsProofAndALostAnswerDoesNotUploadItAgain() async throws {
        let server = PreviewServer(enabling: [.uploads])
        let page = try await open(server)
        let form = page.serviceForm
        form.kind = .accommodation
        form.city = "Alexandria"
        form.guests = 2
        form.amount = "Ã™Â¡Ã™Â¥Ã™Â Ã™Â "
        #expect(form.draft == nil, "a proof is required")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Data("%PDF-1.4".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        form.choose(file)
        form.amount = "a lot"
        #expect(form.isAmountInvalid && form.draft == nil)
        form.amount = "Ã™Â¡Ã™Â¥Ã™Â Ã™Â "
        #expect(form.draft?.amountEGP == 1500)
        await server.failNext("/requests/services", .answerLost)
        await form.send()
        await form.write.retry()
        #expect(form.write.isSaved)
        await page.loadServices()
        let sent = try #require(page.services.value?.first)
        #expect(sent.detail == .accommodation(stay: .hotel, city: "Alexandria", guests: 2))
        #expect(sent.status == .pending && sent.proofName == file.lastPathComponent)
        #expect(page.services.value?.count == 2)
        let keys = await server.writeKeys
        #expect(keys.count == 3, "one upload address, then the request and its check")
        #expect(keys.count == 3 && keys[1] == keys[2])
    }

    @Test func refreshingTheSameServiceRowClosesItsOldProofUntilExplicitlyReopened() async throws {
        let page = try await open()
        let item = try #require(page.services.value?.first)
        let name = try #require(item.proofName)
        func openProof() async {
            let api = page.proofAccess(item)
            await page.proof.openScopedProof(item.id, using: api, link: {
                await api.serviceProofLink(page.context.scope, id: item.id, filename: name)
            }, stillCurrent: { page.canOpenProof(item) })
        }
        await openProof()
        let first = try #require(page.proof.url)
        #expect(FileManager.default.fileExists(atPath: first.path))
        await page.loadServices()
        #expect(page.services.value?.contains(item) == true && page.canOpenProof(item))
        #expect(page.proof.url == nil && !FileManager.default.fileExists(atPath: first.path))
        await openProof()
        #expect(page.proof.url != nil)
        page.proof.invalidateScoped()
    }

    @Test(arguments: [true, false])
    func anUncertainWithdrawalReadsTheSameRowOrRepeatsTheOriginalKey(answerLost: Bool) async throws {
        let server = PreviewServer(enabling: [.uploads])
        let model = try await open(server)
        model.detailsForm.field = .other
        model.detailsForm.value = "Sample non-sensitive request"
        await model.detailsForm.send()
        await model.loadDetails()
        let item = try #require(model.details.value?.first { $0.status == .pending })
        await server.failNext("/cancel", answerLost ? .answerLost : .offline)
        await model.cancel(item)
        #expect(model.cancel.unconfirmedDraft == .details(item.id))
        let firstKey = try #require(await server.writeKeys.last)
        await model.cancel.retry()
        await model.cancellationFinished()
        #expect(model.cancel.isSaved)
        #expect(model.details.value?.first { $0.id == item.id }?.status == .cancelled)
        let keys = await server.writeKeys
        #expect(keys.last == firstKey)
        let calls = await server.requests.filter { $0.hasSuffix("/cancel") }
        #expect(calls.count == (answerLost ? 1 : 2))
    }
}
