import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Documents for an employee")
struct PersonDocumentUploadTests {
    private let features: Set<HRServerFeature> = [.documents, .uploads, .people]
    private let mona = UUID(uuidString: "00000000-0000-4000-8000-000000000201") ?? UUID()

    private func authority(_ documents: SectionReach) -> SessionAuthority {
        SessionAuthority(
            organizationName: "Sample", employeeID: nil, sections: ["home", "documents"],
            reaches: ["home": .all, "documents": documents], revision: 1,
            hrSpaces: HRSpaceAdmission(managementHome: true, employee: .limited)
        )
    }

    @Test func `only A reach over everyone allows it`() {
        func granted(_ reach: SectionReach, on: Set<HRServerFeature>) -> Set<HRCapability> {
            HRWorkspaceAccess.capabilities(authority: authority(reach), features: on)
        }
        #expect(granted(.all, on: features) == [.uploadEmployeeDocuments])
        #expect(granted(.team, on: features).isEmpty)
        #expect(granted(.mine, on: features).isEmpty)
        #expect(granted(.all, on: [.documents]).isEmpty, "uploads are off")
        #expect(granted(.all, on: [.uploads]).isEmpty, "documents are off")
    }

    private func management(_ owner: SignedIn) async throws -> HRFeatureContext {
        let authority = try #require(await owner.session.authority(for: owner.scope))
        let pages = HRWorkspaceAccess.grants(authority: authority, features: features)
            .first(where: { $0.space == .management })?.destinations ?? []
        return HRFeatureContext(
            scope: owner.scope, api: owner.api, space: .management, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: pages, features: features,
            capabilities: HRWorkspaceAccess.capabilities(authority: authority, features: features), language: .english,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
    }

    private func selected(_ context: HRFeatureContext, _ id: UUID) -> PersonModel {
        let dossier = PersonDossierAdmission { area in
            guard context.space == .management, context.can(.management(.people)) else { return false }
            return area == .record || (area == .upload && context.may(.uploadEmployeeDocuments))
        }
        return PersonModel(context: context, id: id, dossier: dossier)
    }

    private func card(_ ending: String = "pdf") throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ending)")
        try Data("%PDF-1.4".utf8).write(to: file)
        return file
    }

    @Test func `the file goes on the chosen record`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await management(owner)
        let person = selected(context, mona)
        #expect(!person.canUploadDocument)
        await person.load()
        person.beginDocumentUpload()
        let upload = try #require(person.documentUpload)
        #expect(upload.kinds.contains(.contract) && upload.kinds.contains(.workPermit))
        #expect(upload.hintKey == "upload.hint.register")
        let file = try card("docx")
        defer { try? FileManager.default.removeItem(at: file) }
        upload.choose(file)
        upload.title = "Signed offer"
        #expect(await upload.submit())
        let list = try await owner.api.documents(owner.scope, employeeID: mona).get()
        #expect(list.contains { $0.title == "Signed offer" && $0.employeeID == mona })
        person.endDocumentUpload()
        #expect(person.documentUpload == nil)
    }

    @Test func `without the capability nothing is sent`() async throws {
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: features))
        let context = try await employee.context(features: features)
        let someoneElse = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000202"))
        let person = PersonModel(context: context, id: someoneElse)
        person.beginDocumentUpload()
        #expect(!person.canUploadDocument && person.documentUpload == nil)
        let upload = DocumentUploadModel(context: context, for: someoneElse)
        let file = try card()
        defer { try? FileManager.default.removeItem(at: file) }
        upload.choose(file)
        #expect(await upload.submit() == false)
        #expect(await employee.server.writeKeys.isEmpty)
    }

    @Test func `only who manages documents sends an office file`() async throws {
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: features))
        let upload = try await DocumentUploadModel(context: employee.context(
            features: features,
            destinations: [.employee(.documents)]
        ))
        let file = try card("docx")
        let text = try card("txt")
        defer { [file, text].forEach { try? FileManager.default.removeItem(at: $0) } }
        upload.choose(file)
        #expect(upload.file == nil && upload.rejection == "upload.invalidType")
        #expect(!upload.kinds.contains(.workPermit))

        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await management(owner)
        let person = selected(context, mona)
        await person.load()
        person.beginDocumentUpload()
        let managed = try #require(person.documentUpload)
        managed.choose(text)
        #expect(managed.file == nil && managed.rejection == "upload.invalidType.register")
    }

    @Test func `a refusal by the server is kept on the form`() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let context = try await management(owner)
        let person = selected(context, mona)
        await person.load()
        person.beginDocumentUpload()
        let upload = try #require(person.documentUpload)
        let file = try card()
        defer { try? FileManager.default.removeItem(at: file) }
        upload.choose(file)
        await owner.server.failNext("/v1/documents", .refused(status: 403, code: "forbidden"))
        #expect(await upload.submit() == false)
        #expect(upload.write.problem?.kind == .denied)
    }
}
