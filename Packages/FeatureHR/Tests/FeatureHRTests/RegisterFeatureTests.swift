import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Assets, company, billing and help")
struct RegisterFeatureTests {
    private let features: Set<HRServerFeature> = [.assets, .people, .company, .billing, .support, .releaseNotes]

    private func owner() async throws -> (SignedIn, HRFeatureContext) {
        let signedIn = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await signedIn.context(features: features, destinations: [.management(.people)])
        return (signedIn, context)
    }

    @Test func anAssetMovesOnlyAsItsStateAllows() async throws {
        let (_, context) = try await owner()
        let list = AssetsModel(context: context)
        await list.load()
        let laptop = try #require(list.rows.first { $0.code == "LT-001" })
        let model = AssetDetailModel(
            context: context, asset: laptop, names: list.names, canManage: true, listChanged: list.load
        )
        await model.move(.giveBack)
        #expect(model.asset == laptop, "nothing is sent for a move this state does not allow")
        let holder = try #require(list.names.first { $0.value == "Mona Sample" }?.key)
        await model.move(.assign(to: holder))
        #expect(model.asset.status == .assigned && model.asset.holderID == holder)
        #expect(!model.asset.canArchive)
        await model.archive()
        #expect(!model.isArchived)
        await model.move(.giveBack)
        #expect(model.asset.status == .inStock && model.asset.holderID == nil && model.asset.returnedDay != nil)
        await model.move(.retire)
        #expect(model.asset.status == .retired)
        await model.move(.unretire)
        await model.archive()
        #expect(model.isArchived)
        #expect(!list.rows.contains { $0.id == laptop.id })
    }

    @Test func anAssetCodeIsUsedOnce() async throws {
        let (_, context) = try await owner()
        let list = AssetsModel(context: context)
        await list.load()
        let form = AssetFormModel(context: context, asset: nil, reload: list.load)
        form.name = "Sample monitor"
        form.code = "LT-001"
        #expect(await !form.save())
        #expect(form.write.problem?.message == "Another asset already has this code.")
        form.code = "MN-001"
        #expect(await form.save())
        list.search = "mn-0"
        #expect(list.rows.map(\.name) == ["Sample monitor"])
    }

    @Test func onlyChangedCompanyFieldsAreSavedAndALostSaveIsCheckedWithTheSameKey() async throws {
        let (signedIn, context) = try await owner()
        let model = CompanyModel(context: context)
        await model.load()
        #expect(model.changes.isEmpty)
        model.draft[.email] = "wrong"
        model.draft[.name] = " "
        await model.save()
        #expect(model.error(.email).key == "error.email" && model.error(.name).key == "error.required")
        #expect(await signedIn.server.writeKeys.isEmpty)

        let office = "office"
        let address = "\(office)@example.invalid"
        model.draft[.email] = address
        model.draft[.name] = "Sample Company"
        model.draft[.phone] = ""
        #expect(Set(model.changes.keys) == [.email, .phone])
        await signedIn.server.failNext("/v1/company/settings", .answerLost)
        await model.save()
        #expect(model.write.unconfirmedDraft != nil)
        await model.write.retry()
        #expect(model.write.isSaved)
        await model.saved()
        let keys = await signedIn.server.writeKeys
        #expect(keys.count == 2 && keys[0] == keys[1])
        #expect(model.draft[.email] == address && model.draft[.phone] == "")
        #expect(model.changes.isEmpty)
    }

    @Test func optionalCompanyFieldsCanBeEmptiedButRequiredOnesCannot() async throws {
        let (signedIn, context) = try await owner()
        let model = CompanyModel(context: context)
        await model.load()
        model.draft[.name] = ""
        await model.save()
        #expect(model.error(.name).key == "error.required")
        model.draft[.name] = model.settings.value?[.name]
        model.draft[.email] = ""
        model.draft[.country] = ""
        model.draft[.phone] = ""
        await model.save()
        #expect(model.write.problem == nil && model.errors.isEmpty)
        let saved = try await signedIn.api.companySettings(signedIn.scope).get()
        #expect(saved[.email] == "" && saved[.country] == "" && saved[.phone] == "")
        #expect(saved[.legalName] == "Sample Company LLC", "an untouched field stays")
    }

    @Test func aStaleCompanySaveKeepsTheEditsOnTheNewerVersion() async throws {
        let (signedIn, context) = try await owner()
        let model = CompanyModel(context: context)
        await model.load()
        let stamp = try #require(model.settings.value?.stamp)
        _ = try await signedIn.api.updateCompanySettings(
            signedIn.scope, key: UUID(), CompanyChange(values: [.industry: "Retail"], stamp: stamp)
        ).get()
        model.draft[.taxId] = "123"
        await model.save()
        #expect(model.write.problem?.kind == .conflict)
        #expect(model.draft[.industry] == "Retail" && model.changes == [.taxId: "123"])
    }

    @Test func billingIsReadAndAnInvoiceFileIsRemovedAfterwards() async throws {
        let (signedIn, _) = try await owner()
        let context = try await signedIn.context(
            features: features, destinations: [.management(.settings)], space: .management
        )
        let admission = BillingAdmission(scope: context.scope, authorityRevision: 0) { true }
        let model = BillingModel(context: context, admission: admission)
        await model.load()
        #expect(model.summary.value?.price == Decimal(string: "1500.5"))
        let first = try #require(model.invoices.value)
        #expect(first.invoices.count == 24 && first.hasMore)
        await model.loadMore()
        #expect(model.invoices.value?.invoices.count == 26 && model.invoices.value?.hasMore == false)
        try await model.open(#require(first.invoices.first))
        let url = try #require(model.previewURL)
        #expect(try Data(contentsOf: url).starts(with: Data("%PDF".utf8)))
        model.previewURL = nil
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(await signedIn.server.requests.allSatisfy { $0.hasPrefix("GET ") || $0.contains("/auth/") })
    }

    @Test func aSupportRequestIsSentOnceAndOthersSeeOnlyTheirOwn() async throws {
        let (signedIn, context) = try await owner()
        let model = SupportModel(context: context)
        await model.load()
        #expect(model.tickets.value?.canViewAll == true)

        let lead = try await SignedIn(.lead, server: signedIn.server)
        let own = try await SupportModel(context: lead.context(features: features))
        await own.load()
        #expect(own.tickets.value?.tickets.isEmpty == true)

        let form = SupportFormModel(context: own.context, reload: own.load)
        form.subject = "Hi"
        #expect(await !form.save())
        #expect(form.write.problem?.message == "Describe it in at least 10 characters.")
        form.subject = "Sample problem"
        form.body = "The sample page is blank."
        await signedIn.server.failNext("/v1/support/tickets", .answerLost)
        #expect(await !form.save())
        #expect(form.write.phase == .unconfirmed)
        #expect(own.tickets.value?.tickets.map(\.subject) == ["Sample problem"])
    }

    @Test func theReporterRepliesOnceAndNobodyElseReadsTheThread() async throws {
        let (signedIn, context) = try await owner()
        let model = SupportModel(context: context)
        await model.load()
        let ticket = try #require(model.tickets.value?.tickets.first)
        let thread = model.threadModel(for: ticket)
        await thread.load()
        #expect(thread.thread.value?.messages.map(\.isMine) == [false])
        thread.text = " Still blank. "
        await signedIn.server.failNext("/replies", .answerLost)
        await thread.send()
        #expect(thread.write.unconfirmedDraft == "Still blank.")
        #expect(model.threadModel(for: ticket) === thread, "leaving the page keeps what is being checked")
        await thread.write.retry()
        await thread.sent()
        #expect(thread.text.isEmpty)
        #expect(thread.thread.value?.messages.map(\.text).last == "Still blank.")
        #expect(thread.thread.value?.messages.count == 2)
        let keys = await signedIn.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)

        let lead = try await SignedIn(.lead, server: signedIn.server)
        let other = try await SupportModel(context: lead.context(features: features)).threadModel(for: ticket)
        await other.load()
        #expect(other.thread.value == nil && other.thread.problem?.kind == .notFound)
    }

    @Test func releaseNotesComeInThePersonsLanguage() async throws {
        let (signedIn, _) = try await owner()
        let english = try await signedIn.api.releaseNotes(signedIn.scope, arabic: false).get()
        let arabic = try await signedIn.api.releaseNotes(signedIn.scope, arabic: true).get()
        #expect(english.map(\.title) == ["Sample leave update"])
        #expect(arabic.first?.category == "الإجازات")
    }
}
