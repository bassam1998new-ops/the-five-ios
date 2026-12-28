import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Documents")
struct DocumentsFeatureTests {
    private let features: Set<HRServerFeature> = [.documents, .uploads, .people]

    private func server() -> PreviewServer {
        PreviewServer(enabling: features)
    }

    @Test func aPersonSeesOnlyTheirOwnDocumentsWithTheirExpiry() async throws {
        let owner = try await SignedIn(.owner, server: server())
        let model = try await DocumentsModel(
            context: owner.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        await model.load()
        #expect(model.rows.map(\.kind) == [.visa], "a wide reach does not widen the personal page")

        let employee = try await SignedIn(.employee, server: owner.server)
        let own = try await DocumentsModel(
            context: employee.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        await own.load()
        #expect(own.rows.map(\.kind) == [.contract, .passport])
        own.statusFilter = .expiring
        #expect(own.rows.map(\.kind) == [.passport])
        own.statusFilter = .all
        own.search = "contr"
        #expect(own.rows.map(\.kind) == [.contract])
    }

    @Test func theManagementListNamesPeopleOnlyWithPeopleAccess() async throws {
        let owner = try await SignedIn(.owner, server: server())
        let named = try await DocumentsModel(
            context: owner.context(features: features, destinations: [.management(.people)]), audience: .everyone
        )
        await named.load()
        #expect(named.rows.count == 3)
        named.statusFilter = .expired
        #expect(named.rows.compactMap { named.names[$0.employeeID] } == ["Omar Sample"])

        let bare = try await DocumentsModel(context: owner.context(features: features), audience: .everyone)
        await bare.load()
        #expect(bare.names.isEmpty && !bare.canUpload)
    }

    @Test func anOpenedFileIsRemovedWhenThePreviewClosesAndOthersStayClosed() async throws {
        let employee = try await SignedIn(.employee, server: server())
        let model = try await DocumentsModel(
            context: employee.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        await model.load()
        try await model.open(#require(model.rows.first))
        let url = try #require(model.preview.url)
        #expect(url.pathExtension == "pdf")
        #expect(try Data(contentsOf: url).starts(with: Data("%PDF".utf8)))
        model.preview.url = nil
        #expect(!FileManager.default.fileExists(atPath: url.path))

        let someoneElses = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000009103"))
        let refused = await employee.api.documentLink(employee.scope, id: someoneElses)
        #expect(refused == .failure(APIProblem(
            .notFound, message: "This was not found."
        )))
        #expect(DocumentPreviewFile.safeName("../../a:b.pdf") == "-..-a-b.pdf")
    }

    @Test func aPersonalPageCannotOpenAnUnlistedDocument() async throws {
        let employee = try await SignedIn(.employee, server: server())
        let owner = try await SignedIn(.owner, server: employee.server)
        let management = try await DocumentsModel(context: owner.context(features: features), audience: .everyone)
        let own = try await DocumentsModel(
            context: employee.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        await management.load()
        await own.load()
        let foreign = try #require(management.rows.first { $0.employeeID != own.context.employeeID })
        let before = await employee.server.requests
        await own.open(foreign)
        #expect(own.preview.url == nil)
        #expect(await employee.server.requests == before)
    }

    @Test func openingAnotherPreviewDoesNotDeleteTheFirstOne() async throws {
        let employee = try await SignedIn(.employee, server: server())
        let first = try await DocumentsModel(
            context: employee.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        let second = try await DocumentsModel(
            context: employee.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        await first.load()
        await second.load()
        try await first.open(#require(first.rows.first))
        let firstURL = try #require(first.preview.url)
        try await second.open(#require(second.rows.last))
        let secondURL = try #require(second.preview.url)
        #expect(firstURL != secondURL)
        #expect(FileManager.default.fileExists(atPath: firstURL.path))
        #expect(FileManager.default.fileExists(atPath: secondURL.path))
        first.preview.url = nil
        #expect(!FileManager.default.fileExists(atPath: firstURL.path))
        #expect(FileManager.default.fileExists(atPath: secondURL.path))
    }

    @Test func aRevokedListClosesItsAlreadyOpenCopy() async throws {
        let employee = try await SignedIn(.employee, server: server())
        let model = try await DocumentsModel(
            context: employee.context(features: features, destinations: [.employee(.documents)]),
            audience: .mine
        )
        await model.load()
        try await model.open(#require(model.rows.first))
        let shown = try #require(model.preview.url)
        await employee.server.failNext("/v1/documents", .refused(status: 403, code: "forbidden"))
        await model.load()
        #expect(model.preview.url == nil)
        #expect(!FileManager.default.fileExists(atPath: shown.path))
    }

    @Test func cleanupRejectsOldPreviewFoldersButLeavesExternalCopiesAlone() throws {
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let owner = DocumentPreviewOwner(root: fixture.appendingPathComponent("preview", isDirectory: true))
        let old = owner.folder()
        let file = try owner.write(Data("%PDF-1.4".utf8), named: "sample.pdf", in: old)
        let saved = fixture.appendingPathComponent("saved.pdf")
        try FileManager.default.copyItem(at: file, to: saved)
        owner.removeAll()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: saved.path))
        #expect(throws: CocoaError.self) {
            try owner.write(Data("%PDF-1.4".utf8), named: "late.pdf", in: old)
        }
        let current = try owner.write(Data("%PDF-1.4".utf8), named: "new.pdf", in: owner.folder())
        #expect(FileManager.default.fileExists(atPath: current.path))
    }

    @Test func anExpiryDayGivenAtUploadShowsAsExpiringSoon() async throws {
        let employee = try await SignedIn(.employee, server: server())
        let context = try await employee.context(features: features, destinations: [.employee(.documents)])
        let model = DocumentUploadModel(context: context)
        let card = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Data("%PDF-1.4".utf8).write(to: card)
        defer { try? FileManager.default.removeItem(at: card) }
        model.choose(card)
        model.title = "Visa"
        model.hasExpiry = true
        model.expiry = Date().addingTimeInterval(10 * 24 * 60 * 60)
        #expect(await model.submit())

        let list = DocumentsModel(context: context, audience: .mine)
        await list.load()
        let added = try #require(list.rows.first { $0.title == "Visa" })
        #expect(added.expiryDay == WorkplaceTime.day(of: model.expiry))
        #expect(list.expiry(of: added) == .expiring(days: 10))
    }

    @Test func aLostAnswerRegistersTheUploadedFileOnce() async throws {
        let employee = try await SignedIn(.employee, server: server())
        let context = try await employee.context(features: features, destinations: [.employee(.documents)])
        let model = DocumentUploadModel(context: context)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let text = folder.appendingPathComponent("notes.txt")
        try Data("x".utf8).write(to: text)
        model.choose(text)
        #expect(model.file == nil && model.rejection == "upload.invalidType")
        let large = folder.appendingPathComponent("large.pdf")
        try Data(count: DocumentUploadModel.ownLimit + 1).write(to: large)
        model.choose(large)
        #expect(model.file == nil && model.rejection == "upload.tooLarge")

        let card = folder.appendingPathComponent("card.pdf")
        try Data("%PDF-1.4".utf8).write(to: card)
        model.choose(card)
        #expect(model.title == "card")
        await employee.server.failNext("/v1/documents", .answerLost)
        #expect(await model.submit() == false)
        #expect(model.write.unconfirmedDraft != nil)
        #expect(await model.submit() == false, "only the status check is allowed now")
        await model.write.retry()
        #expect(model.write.isSaved)

        let requests = await employee.server.requests
        #expect(requests.filter { $0.hasPrefix("PUT ") }.count == 1)
        let keys = await employee.server.writeKeys
        #expect(keys.count == 3 && keys[1] == keys[2], "one for the upload link, then one for the record and its check")
        let list = try await employee.api.documents(employee.scope, employeeID: context.employeeID).get()
        #expect(list.filter { $0.title == "card" }.count == 1)
    }
}
