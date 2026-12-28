import CoreAuth
import CoreContracts
@testable import CoreNetwork
import CoreObservability
@testable import FeatureHR
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Hold exactly one already executed synthetic response. Every other call uses the real preview transport.
private actor HeldDossierWire: ClientTransport {
    let server: PreviewServer
    let target: String
    private var held = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    init(server: PreviewServer, target: String) {
        self.server = server
        self.target = target
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let answer = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        if operationID == target, !held, !released {
            held = true
            await withCheckedContinuation { continuation = $0 }
        }
        return answer
    }

    func waitForResponse() async -> Bool {
        for _ in 0 ..< 400 {
            if held { return true }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return false }
        }
        return false
    }

    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

/// Retire only the route when an actual synthetic credential returns, before the generated GET sends.
private struct RetiringPersonReadAuthorization: SessionAuthorizationProviding {
    let base: AuthSession
    let route: HRFeatureRetirement

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        let credential = try await base.authorizedCredential(for: scope)
        await route.retire()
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
private final class DossierReports {
    var kinds: [APIProblem.Kind] = []
}

@MainActor
private final class DossierFixture {
    static let features: Set<HRServerFeature> = [.people, .documents, .uploads, .leave, .leaveTeam]
    let me: SignedIn
    let wire: HeldDossierWire
    let context: HRFeatureContext
    let owner = PersonDossierAdmissionOwner()
    let reports: DossierReports
    let employee = UUID(uuidString: "00000000-0000-4000-8000-000000000201") ?? UUID()
    var documentsEnabled = true

    init(holding target: String) async throws {
        me = try await SignedIn(.owner, server: PreviewServer(enabling: Self.features))
        wire = HeldDossierWire(server: me.server, target: target)
        let candidate = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: wire
        )
        let connection = try #require(candidate)
        let reports = DossierReports()
        self.reports = reports
        let authority = try #require(await me.session.authority(for: me.scope))
        let pages = HRWorkspaceAccess.grants(authority: authority, features: Self.features)
            .first(where: { $0.space == .management })?.destinations ?? []
        context = HRFeatureContext(
            scope: me.scope, api: connection.api(authorization: me.session), space: .management,
            organizationName: authority.organizationName, employeeID: authority.employeeID, destinations: pages,
            features: Self.features, capabilities: HRWorkspaceAccess.capabilities(
                authority: authority,
                features: Self.features
            ),
            language: .english, open: { _ in }, report: { reports.kinds.append($0.kind) },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
        owner.becameActive()
        owner.verifiedWorkspace()
    }

    func admission() throws -> PersonDossierAdmission {
        let candidate = owner.admission(scope: me.scope, revision: 1) { [weak self] area in
            guard let self, context.can(.management(.people)) else { return false }
            switch area {
            case .record: return true
            case .leave: return context.can(.management(.leaves))
            case .documents: return documentsEnabled && context.can(.management(.documents))
            case .upload: return documentsEnabled && context.may(.uploadEmployeeDocuments)
            }
        }
        return try #require(candidate)
    }

    func record(_ subject: UUID? = nil) async throws -> PersonModel {
        let requested = subject ?? employee
        let model = try PersonModel(context: context, id: requested, dossier: admission())
        await model.load()
        try #require(model.record.value?.id == requested && model.recordAdmission != nil)
        return model
    }

    func upload() async throws -> (PersonModel, DocumentUploadModel) {
        let person = try await record()
        person.beginDocumentUpload()
        let upload = try #require(person.documentUpload)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Data("%PDF-1.4".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        upload.choose(url)
        upload.title = "Reviewed sample dossier"
        try #require(upload.file != nil)
        return (person, upload)
    }
}

@MainActor
@Suite("Selected record live admission and retirement")
struct PersonDossierAdmissionTests {
    @Test func `same scope flag removal retires old records and their only private copy`() async throws {
        let fixture = try await DossierFixture(holding: "never")
        let record = try await fixture.record()
        let selected = try #require(record.recordAdmission)
        let model = DocumentsModel(context: fixture.context, audience: .person(fixture.employee), admission: selected)
        await model.load()
        try await model.open(#require(model.rows.first))
        let privateCopy = try #require(model.preview.url)
        let unrelated = DocumentsModel(context: fixture.context, audience: .everyone)
        await unrelated.load()
        try await unrelated.open(#require(unrelated.rows.first))
        let otherCopy = try #require(unrelated.preview.url)
        fixture.documentsEnabled = false
        fixture.owner.suspend()
        #expect(record.record.value == nil && !record.canUploadDocument)
        #expect(model.rows.isEmpty && model.preview.url == nil)
        #expect(!FileManager.default.fileExists(atPath: privateCopy.path))
        #expect(FileManager.default.fileExists(atPath: otherCopy.path))
        fixture.owner.verifiedWorkspace()
        let fresh = try await fixture.record()
        #expect(fresh.recordAdmission?.id != selected.id && !selected.isCurrent)
        #expect(fresh.recordAreas == [.overview, .leaves] && !fresh.canUploadDocument)
        let calls = await fixture.me.server.requests
        await model.load()
        #expect(await fixture.me.server.requests == calls)
    }

    @Test func `refreshing A record discards an earlier file even for the same listed ID`() async throws {
        let fixture = try await DossierFixture(holding: "storage")
        let record = try await fixture.record()
        let model = DocumentsModel(
            context: fixture.context,
            audience: .person(fixture.employee),
            admission: record.recordAdmission
        )
        await model.load()
        let document = try #require(model.rows.first)
        let opening = Task { await model.open(document) }
        defer {
            Task { await fixture.wire.release() }
            opening.cancel()
        }
        try #require(await fixture.wire.waitForResponse())
        await model.load()
        #expect(model.rows.contains(document) && model.preview.url == nil && model.preview.openingID == nil)
        await model.open(document)
        let newer = try #require(model.preview.url)
        let newerBytes = try Data(contentsOf: newer)
        #expect(model.preview.presentedID == document.id)
        await fixture.wire.release()
        await opening.value
        #expect(model.preview.url == newer && model.preview.problem == nil)
        #expect(FileManager.default.fileExists(atPath: newer.path))
        #expect(try Data(contentsOf: newer) == newerBytes)
    }

    @Test func retiredPersonRouteCannotSendWithItsReturningCredential() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["people"]))
        let authority = try #require(await me.session.authority(for: me.scope))
        let connection = try #require(ServerConnection.preview(me.server))
        let route = HRFeatureRetirement()
        let dossier = PersonDossierAdmission { _ in true }
        let context = HRFeatureContext(
            scope: me.scope, api: connection.api(authorization: RetiringPersonReadAuthorization(
                base: me.session, route: route
            )), space: .management, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: [.management(.people)], features: [.people],
            language: .english, open: { _ in }, report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {}), retirement: route
        )
        let employee = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000201"))
        let record = PersonModel(context: context, id: employee, dossier: dossier)
        let requests = await me.server.requests
        await record.load()
        #expect(route.isRetired && dossier.isCurrent)
        #expect(record.record.value == nil && record.recordAdmission == nil)
        #expect(await me.server.requests == requests)
    }

    @Test func `missing or refreshing person never admits the managed picker`() async throws {
        let fixture = try await DossierFixture(holding: "getPersonRecord")
        let model = try PersonModel(context: fixture.context, id: fixture.employee, dossier: fixture.admission())
        model.beginDocumentUpload()
        #expect(model.documentUpload == nil)
        let opening = Task { await model.load() }
        defer {
            Task { await fixture.wire.release() }
            opening.cancel()
        }
        try #require(await fixture.wire.waitForResponse())
        model.beginDocumentUpload()
        #expect(!model.canUploadDocument && model.documentUpload == nil)
        await fixture.wire.release()
        await opening.value
        #expect(model.canUploadDocument)
        await fixture.me.server.failNext("/v1/people/\(fixture.employee.uuidString.lowercased())", .offline)
        await model.load()
        model.beginDocumentUpload()
        #expect(!model.canUploadDocument && model.recordAdmission == nil && model.documentUpload == nil)
    }

    @Test func `a held sign answer cannot put or register after retirement`() async throws {
        let fixture = try await DossierFixture(holding: "signUpload")
        let (record, upload) = try await fixture.upload()
        let sending = Task { await upload.submit() }
        defer {
            Task { await fixture.wire.release() }
            sending.cancel()
        }
        try #require(await fixture.wire.waitForResponse())
        let calls = await fixture.me.server.requests
        fixture.owner.suspend()
        #expect(record.record.value == nil && !upload.isAdmitted && upload.file == nil)
        await fixture.wire.release()
        #expect(await sending.value == false)
        #expect(await fixture.me.server.requests == calls)
        #expect(await fixture.me.server.writeKeys.count == 1)
        #expect(!upload.write.isSaved)
        #expect(!calls.contains { $0.hasPrefix("PUT ") || $0 == "POST /v1/documents" })
    }

    @Test func `an original confirmed registration does not become A false refusal`() async throws {
        let fixture = try await DossierFixture(holding: "registerDocument")
        let (record, upload) = try await fixture.upload()
        let sending = Task { await upload.submit() }
        defer {
            Task { await fixture.wire.release() }
            sending.cancel()
        }
        try #require(await fixture.wire.waitForResponse())
        let calls = await fixture.me.server.requests
        fixture.owner.suspend()
        record.endDocumentUpload()
        #expect(record.documentUpload === upload, "the old sheet cannot discard a sent registration")
        await fixture.wire.release()
        #expect(await sending.value && upload.write.isSaved && !upload.isAdmitted)
        #expect(await fixture.me.server.requests == calls)
        let rows = try await fixture.me.api.documents(fixture.me.scope, employeeID: fixture.employee).get()
        guard case let .confirmed(id) = upload.write.phase else {
            Issue.record("Missing original receipt")
            return
        }
        #expect(rows
            .contains { $0.id == id && $0.title == "Reviewed sample dossier" && $0.employeeID == fixture.employee })
    }

    @Test func retiredSignInCallbacksKeepAnOriginalReceiptWithoutAnUnscopedReload() async throws {
        let fixture = try await DossierFixture(holding: "postPeopleIdSigninReset")
        let person = try await fixture.record()
        let access = person.access
        try #require(access.signIn.value?.canResetSignIn == true)
        let sent = Task { await access.perform(.resetSignIn) }
        defer {
            Task { await fixture.wire.release() }
            sent.cancel()
        }
        try #require(await fixture.wire.waitForResponse())
        let calls = await fixture.me.server.requests
        fixture.owner.suspend()
        #expect(access.signIn.value == nil && access.invite == nil)
        await access.load()
        #expect(await fixture.me.server.requests == calls)
        await fixture.wire.release()
        await sent.value
        #expect(access.change.isSaved && access.changed == nil && access.signIn.value == nil)
        await access.confirmed(.resetSignIn)
        #expect(await fixture.me.server.requests == calls)
        #expect(await fixture.me.server.writeKeys.count == 1)
    }

    @Test func selectedAccessLostAnswerCannotReplayThroughAReplacementOfTheSameRecord() async throws {
        let fixture = try await DossierFixture(holding: "never")
        let record = try await fixture.record()
        let old = try #require(record.recordAdmission)
        let access = record.access
        await fixture.me.server.failNext("/sign-in/reset", .answerLost)
        await access.perform(.resetSignIn)
        #expect(access.change.unconfirmedDraft == .resetSignIn)
        let keys = await fixture.me.server.writeKeys
        try #require(keys.count == 1)
        await record.load()
        let fresh = try #require(record.recordAdmission)
        #expect(fresh !== old && old.isRetired && fresh.isCurrent)
        let calls = await fixture.me.server.requests
        #expect(await access.change.retry() == nil)
        #expect(access.change.unconfirmedDraft == .resetSignIn && !access.change.isSaved)
        #expect(await fixture.me.server.writeKeys == keys)
        #expect(await fixture.me.server.requests == calls && fresh.isCurrent)
    }

    @Test func aRetiredInviteRefusalDoesNotReportAgainstAFreshSelectedLease() async throws {
        let fixture = try await DossierFixture(holding: "postPeopleIdInvite")
        let subject = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000250"))
        let record = try await fixture.record(subject)
        let old = try #require(record.recordAdmission)
        let access = record.access
        try #require(access.signIn.value?.canInvite == true)
        await fixture.me.server.failNext("/invite", .refused(status: 401, code: "unauthenticated"))
        let sending = Task { await access.send(.link) }
        defer {
            Task { await fixture.wire.release() }
            sending.cancel()
        }
        try #require(await fixture.wire.waitForResponse())
        await record.load()
        let fresh = try #require(record.recordAdmission)
        #expect(fresh !== old && old.isRetired && fresh.isCurrent)
        let calls = await fixture.me.server.requests
        await fixture.wire.release()
        await sending.value
        #expect(access.invite == nil && fresh.isCurrent && fixture.reports.kinds.isEmpty)
        #expect(await fixture.me.server.requests == calls)
    }

    @Test func `uncertain registration retains its exact draft but cannot replay after retirement`() async throws {
        let fixture = try await DossierFixture(holding: "never")
        let (_, upload) = try await fixture.upload()
        await fixture.me.server.failNext("/v1/documents", .answerLost)
        #expect(await upload.submit() == false)
        let original = try #require(upload.write.unconfirmedDraft)
        let calls = await fixture.me.server.requests
        let keys = await fixture.me.server.writeKeys
        fixture.owner.suspend()
        #expect(await upload.write.retry() == nil)
        #expect(upload.write.unconfirmedDraft == original && !upload.write.isSaved)
        #expect(await fixture.me.server.requests == calls)
        #expect(await fixture.me.server.writeKeys == keys)
    }
}
