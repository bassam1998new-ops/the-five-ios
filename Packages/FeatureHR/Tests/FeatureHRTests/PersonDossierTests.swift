import CoreAuth
import CoreContracts
import CoreEntitlements
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("The selected employee's record sections")
struct PersonDossierTests {
    private let features: Set<HRServerFeature> = [.people, .documents, .leave, .uploads]

    private func id(_ suffix: String) throws -> UUID {
        try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000\(suffix)"))
    }

    private func context(_ signedIn: SignedIn, space: HRSpace = .management) async throws -> HRFeatureContext {
        let authority = try #require(await signedIn.session.authority(for: signedIn.scope))
        let pages = HRWorkspaceAccess.grants(authority: authority, features: features)
            .first(where: { $0.space == space })?.destinations ?? []
        return HRFeatureContext(
            scope: signedIn.scope, api: signedIn.api, space: space, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: pages, features: features,
            capabilities: HRWorkspaceAccess.capabilities(authority: authority, features: features), language: .english,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
    }

    private func dossier(_ context: HRFeatureContext) -> PersonDossierAdmission {
        PersonDossierAdmission { area in
            guard context.space == .management, context.can(.management(.people)), context.has(.people) else {
                return false
            }
            switch area {
            case .record: return true
            case .leave: return context.has(.leave) && context.can(.management(.leaves))
            case .documents: return context.has(.documents) && context.can(.management(.documents))
            case .upload: return context.may(.uploadEmployeeDocuments) && context.can(.management(.documents))
            }
        }
    }

    @Test func `management documents needs all but the employee own page is unchanged`() {
        let employee = UUID()
        for reach in [SectionReach.all, .team, .mine, .none] {
            let reaches: [String: SectionReach] = ["home": .all, "people": .all, "documents": reach]
            let authority = SessionAuthority(
                organizationName: "Sample", employeeID: employee, sections: Set(reaches.keys),
                reaches: reaches, revision: 1, hrSpaces: HRSpaceAdmission(
                    managementHome: true,
                    employee: .linked(employee)
                )
            )
            let grants = HRWorkspaceAccess.grants(authority: authority, features: [.people, .documents])
            let management = grants.first { $0.space == .management }?.destinations ?? []
            let own = grants.first { $0.space == .employee }?.destinations ?? []
            #expect(management.contains(.management(.documents)) == (reach == .all))
            #expect(own.contains(.employee(.documents)), "independent linked Employee docs are unchanged")
        }
        let limited = SessionAuthority(
            organizationName: "Sample", employeeID: nil, sections: ["home", "documents"],
            reaches: ["home": .all, "documents": .all], revision: 1,
            hrSpaces: HRSpaceAdmission(managementHome: true, employee: .limited)
        )
        let limitedPages = HRWorkspaceAccess.grants(authority: limited, features: [.documents])
            .first(where: { $0.space == .employee })?.destinations ?? []
        #expect(!limitedPages.contains(.employee(.documents)))
    }

    @Test func `only the verified person and independently admitted tabs become available`() async throws {
        let server = PreviewServer(enabling: features)
        let owner = try await SignedIn(.owner, server: server)
        let mona = try id("201")
        let context = try await context(owner)
        let model = PersonModel(context: context, id: mona, dossier: dossier(context))
        #expect(model.recordAreas == [.overview])
        await model.load()
        #expect(model.record.value?.id == mona)
        #expect(model.recordAreas == [.overview, .leaves, .documents])
        #expect(!model.relatedPages.contains(.management(.leaves)) && !model.relatedPages
            .contains(.management(.documents)))
        let absent = PersonModel(context: context, id: UUID(), dossier: dossier(context))
        await absent.load()
        #expect(absent.recordAreas == [.overview])
        await server.setReach("documents", "team", for: .owner)
        let changed = try await SignedIn(.owner, server: server)
        let scoped = try await self.context(changed)
        let narrowed = PersonModel(context: scoped, id: mona, dossier: dossier(scoped))
        await narrowed.load()
        #expect(narrowed.recordAreas == [.overview, .leaves])
    }

    @Test func `documents are scoped to this record and open only their own listed file`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await context(owner)
        let mona = try id("201"), omar = try id("202")
        let first = DocumentsModel(
            context: context,
            audience: .person(mona),
            admission: dossier(context).selected(mona)
        )
        let second = DocumentsModel(
            context: context,
            audience: .person(omar),
            admission: dossier(context).selected(omar)
        )
        await first.load()
        await second.load()
        #expect(first.rows.count == 2 && first.rows.allSatisfy { $0.employeeID == mona })
        #expect(second.rows.count == 1 && second.rows.allSatisfy { $0.employeeID == omar })
        #expect(first.names.isEmpty && second.names.isEmpty)
        let before = await owner.server.requests
        #expect(!before.contains("GET /v1/people"), "the selected file list did not read other people's names")
        try await first.open(#require(second.rows.first))
        #expect(first.preview.url == nil)
        #expect(await owner.server.requests == before)
        try await first.open(#require(first.rows.first))
        let copy = try #require(first.preview.url)
        #expect(FileManager.default.fileExists(atPath: copy.path))
        await owner.server.setReach("documents", "team", for: .owner)
        await first.load()
        #expect(first.documents.value == nil && first.documents.problem?.kind == .denied)
        #expect(first.preview.url == nil && !FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func `the existing reviewed upload refreshes only the selected record`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await context(owner)
        let mona = try id("201"), omar = try id("202")
        let record = PersonModel(context: context, id: mona, dossier: dossier(context))
        await record.load()
        let documents = DocumentsModel(context: context, audience: .person(mona), admission: record.recordAdmission)
        let other = DocumentsModel(
            context: context,
            audience: .person(omar),
            admission: dossier(context).selected(omar)
        )
        await documents.load()
        record.beginDocumentUpload()
        let upload = try #require(record.documentUpload)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Data("%PDF-1.4".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        upload.choose(file)
        upload.title = "Sample reviewed file"
        await owner.server.failNext("/v1/documents", .answerLost)
        #expect(await upload.submit() == false)
        record.endDocumentUpload()
        #expect(record.documentUpload === upload)
        record.beginDocumentUpload()
        #expect(record.documentUpload === upload)
        await upload.write.retry()
        #expect(upload.write.isSaved)
        await documents.load()
        await other.load()
        #expect(documents.rows.filter { $0.title == "Sample reviewed file" && $0.employeeID == mona }.count == 1)
        #expect(other.rows.allSatisfy { $0.title != "Sample reviewed file" })
        let keys = await owner.server.writeKeys
        try #require(keys.count == 3)
        #expect(keys[1] == keys[2])
    }

    @Test func `leave pages are exact and unreturned balances do not become zero`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await context(owner)
        let mona = try id("201"), unreturned = try id("250")
        let first = PersonLeaveDetailsModel(context: context, person: mona, admission: dossier(context).selected(mona))
        await first.load()
        #expect(first.hasReturnedBalance)
        #expect(first.history.value?.items.count == 3 && first.history.value?.hasMore == true)
        await first.loadMore()
        let history = try #require(first.history.value)
        #expect(history.items.count == 4 && !history.hasMore)
        #expect(history.items.allSatisfy { $0.request.employeeID == mona })
        #expect(Set(history.items.map(\.id)).count == 4)
        let record = PersonModel(context: context, id: unreturned, dossier: dossier(context))
        await record.load()
        let absent = PersonLeaveDetailsModel(context: context, person: unreturned, admission: record.recordAdmission)
        await absent.load()
        #expect(absent.balances.value == .notReturned && !absent.hasReturnedBalance)
        #expect(absent.history.value?.items.isEmpty == true)
        #expect(await owner.server.writeKeys.isEmpty)
    }

    @Test func `a denied balance is independent but A revoked history page clears both`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await context(owner)
        let mona = try id("201")
        let model = PersonLeaveDetailsModel(context: context, person: mona, admission: dossier(context).selected(mona))
        await owner.server.failNext("/v1/leave/team/balances", .refused(status: 403, code: "forbidden"))
        await model.load()
        #expect(model.history.value?.items.count == 3 && model.balances.problem?.kind == .denied)
        await owner.server.failNext("/v1/leave/team/employees/", .refused(status: 403, code: "forbidden"))
        await model.loadMore()
        #expect(model.history.value == nil && model.balances.value == nil && model.history.problem?.kind == .denied)
    }

    @Test func `the employee space cannot ask for A colleagues record sections`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await context(owner, space: .employee)
        let mona = try id("201")
        let documents = DocumentsModel(context: context, audience: .person(mona))
        let leave = PersonLeaveDetailsModel(context: context, person: mona)
        let before = await owner.server.requests
        await documents.load()
        await leave.load()
        #expect(documents.documents.problem?.kind == .denied && leave.history.problem?.kind == .denied)
        #expect(await owner.server.requests == before)
    }
}
