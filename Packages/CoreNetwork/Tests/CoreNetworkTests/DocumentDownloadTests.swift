import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@Suite("Document downloads")
struct DocumentDownloadTests {
    private static let id = UUID(uuid: (0, 0, 0, 0, 0, 0, 64, 0, 128, 0, 0, 0, 0, 0, 145, 1))
    private static let path = "/v1/documents/00000000-0000-4000-8000-000000009101/download"
    private static let pdf = Data("%PDF-1.4\n% Sample file\n".utf8)

    @Test(arguments: [
        StorageReply(status: 400, json: #"{"code":"InvalidJWT"}"#),
        StorageReply(status: 401, json: #"{"error":"ExpiredToken"}"#),
    ])
    func anExpiredSignedLinkIsReissuedOnceWithoutSendingAccountCredentials(expired: StorageReply) async throws {
        let setup = try await fixture([expired, .pdf])
        let file = try await setup.api.downloadedDocument(setup.employee.scope, id: Self.id).get()
        #expect(file.contentType == "application/pdf")
        #expect(file.name == "Sample contract.pdf")
        #expect(file.data == Self.pdf)
        #expect(await linkCalls(setup.employee.server) == 2)
        #expect(await setup.storage.calls == 2)
        #expect(await Set(setup.storage.storagePaths).count == 2, "the refreshed signed address replaces the old one")
        #expect(await setup.storage.accountCredentialsSeen == false)
    }

    @Test(arguments: [
        StorageReply(status: 403, json: #"{"code":"InvalidJWT"}"#),
        StorageReply(status: 401, json: #"{"code":"AccessDenied"}"#),
        StorageReply(status: 400, json: #"{"code":"AccessDenied","message":"ExpiredToken"}"#),
        StorageReply(status: 400, json: #"{"message":"InvalidJWT"}"#),
        StorageReply(status: 404, json: #"{"error":"ExpiredToken"}"#),
        StorageReply(status: 503, json: #"{"code":"ExpiredToken"}"#),
    ])
    func otherStorageFailuresNeverStartAnotherAuthorizedRead(rejection: StorageReply) async throws {
        let setup = try await fixture([rejection, .pdf])
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.unreachable)))
        #expect(await linkCalls(setup.employee.server) == 1)
        #expect(await setup.storage.calls == 1)
    }

    @Test func repeatedExpirationStopsAfterOneReissue() async throws {
        let expired = StorageReply(status: 400, json: #"{"code":"InvalidJWT"}"#)
        let setup = try await fixture([expired, expired, .pdf])
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.unreachable)))
        #expect(await linkCalls(setup.employee.server) == 2)
        #expect(await setup.storage.calls == 2)
    }

    @Test(arguments: [403, 404])
    func denialOfTheFreshDocumentLinkStopsBeforeAnotherStorageRead(status: Int) async throws {
        let setup = try await fixture([StorageReply(status: 400, json: #"{"code":"ExpiredToken"}"#), .pdf])
        await setup.employee.server.failNext(Self.path, .refused(
            status: status, code: status == 403 ? "forbidden" : "not_found"
        ), skipping: 1)
        let result = await setup.api.downloadedDocument(setup.employee.scope, id: Self.id)
        guard case let .failure(problem) = result else { Issue.record("A refused document must not open"); return }
        #expect(problem.kind == (status == 403 ? .denied : .notFound))
        #expect(await linkCalls(setup.employee.server) == 2)
        #expect(await setup.storage.calls == 1)
    }

    @Test func anotherPersonsDocumentNeverReachesStorage() async throws {
        let setup = try await fixture([.pdf])
        let other = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000009103"))
        let result = await setup.api.downloadedDocument(setup.employee.scope, id: other)
        guard case let .failure(problem) = result else { Issue.record("Another employee's file opened"); return }
        #expect(problem.kind == .notFound)
        #expect(await setup.storage.calls == 0)
    }

    @Test(arguments: [
        StorageReply(status: 200, type: "text/html", data: Data("<html>not a file</html>".utf8)),
        StorageReply(status: 200, type: "application/pdf", data: Data("<html>not a file</html>".utf8)),
        StorageReply(status: 200, type: "application/pdf", data: Data()),
        StorageReply(status: 206, type: "application/pdf", data: StorageReply.pdf.data),
        StorageReply(status: 200, type: "application/pdf", data: StorageReply.pdf.data, length: "20971521"),
        StorageReply(status: 200, type: "application/pdf", data: StorageReply.pdf.data, length: "1"),
        StorageReply(status: 200, type: "application/pdf", data: StorageReply.pdf.data, length: "-1"),
    ])
    func badFileResponsesNeverBecomePreviews(reply: StorageReply) async throws {
        let setup = try await fixture([reply])
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.unreachable)))
        #expect(await linkCalls(setup.employee.server) == 1)
        #expect(await setup.storage.calls == 1)
    }

    @Test func theStreamSizeIsBoundedEvenWithoutAContentLength() async throws {
        var data = Self.pdf
        data.append(Data(count: LiveAPI.fileLimit))
        let setup = try await fixture([StorageReply(status: 200, type: "application/pdf", data: data)])
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.unreachable)))
        #expect(await setup.storage.calls == 1)
    }

    @Test func anEndedSessionCannotSignOrFetchAnotherLink() async throws {
        let setup = try await fixture([.pdf])
        _ = await setup.employee.session.signOut()
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.signedOut)))
        #expect(await linkCalls(setup.employee.server) == 0)
        #expect(await setup.storage.calls == 0)
    }

    @Test func retirementDuringStoragePreventsReissueAndPresentation() async throws {
        let expired = StorageReply(status: 400, json: #"{"code":"InvalidJWT"}"#)
        let setup = try await fixture([expired, .pdf], retireDuringStorage: true)
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.signedOut)))
        #expect(await linkCalls(setup.employee.server) == 1)
        #expect(await setup.storage.calls == 1)
    }

    @Test func aTransportFailureDoesNotRenewTheSignedLink() async throws {
        let setup = try await fixture([])
        #expect(await setup.api.downloadedDocument(setup.employee.scope, id: Self.id) == .failure(.init(.unreachable)))
        #expect(await linkCalls(setup.employee.server) == 1)
        #expect(await setup.storage.calls == 1)
    }

    @Test func everyGeneratedDocumentTypeHasASafeExtension() {
        let compound = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
        let zip = Data([0x50, 0x4B, 0x03, 0x04])
        let known = [
            "application/pdf": Self.pdf,
            "image/jpeg": Data([0xFF, 0xD8, 0xFF]),
            "image/png": Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
            "image/webp": Data("RIFF0000WEBP".utf8),
            "image/gif": Data("GIF89a".utf8),
            "image/heic": Data("0000ftypheic".utf8),
            "image/heif": Data("0000ftypmif1".utf8),
            "application/msword": compound,
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document": zip,
            "application/vnd.ms-excel": compound,
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": zip,
        ]
        for (type, bytes) in known {
            #expect(Components.Schemas.CreateDocumentRequest.contentTypePayload(rawValue: type) != nil)
            #expect(DocumentDownloadType.fileExtension(type) != nil)
            #expect(DocumentDownloadType.matches(bytes, contentType: type))
            #expect(!DocumentDownloadType.matches(Data("<script>".utf8), contentType: type))
        }
        #expect(DocumentDownloadType.fileExtension("text/html") == nil)
    }

    private struct Setup {
        let employee: SignedIn
        let storage: DocumentStorageFixture
        let api: LiveAPI
    }

    private func fixture(_ replies: [StorageReply], retireDuringStorage: Bool = false) async throws -> Setup {
        let employee = try await SignedIn(.employee, server: PreviewServer(enabling: ["documents"]))
        let storage = DocumentStorageFixture(
            server: employee.server, replies: replies, retire: retireDuringStorage ? employee.session : nil
        )
        let api = LiveAPI(
            serverURL: employee.api.serverURL, network: employee.api.network, authorization: employee.session,
            transport: storage
        )
        return Setup(employee: employee, storage: storage, api: api)
    }

    private func linkCalls(_ server: PreviewServer) async -> Int {
        await server.requests.filter { $0 == "GET " + Self.path }.count
    }
}

struct StorageReply: Sendable {
    let status: Int
    let type: String
    let data: Data
    let length: String?

    init(status: Int, type: String, data: Data, length: String? = nil) {
        self.status = status
        self.type = type
        self.data = data
        self.length = length
    }

    init(status: Int, json: String) {
        self.init(status: status, type: "application/json", data: Data(json.utf8))
    }

    static let pdf = StorageReply(status: 200, type: "application/pdf", data: Data("%PDF-1.4\n% Sample file\n".utf8))
}

/// A fixture on the existing in-process generated API, never a real storage network request.
private actor DocumentStorageFixture: ClientTransport {
    let server: PreviewServer
    var replies: [StorageReply]
    let retire: AuthSession?
    private(set) var calls = 0
    private(set) var storagePaths: [String] = []
    private(set) var accountCredentialsSeen = false
    private var signedLinks = 0

    init(server: PreviewServer, replies: [StorageReply], retire: AuthSession?) {
        self.server = server
        self.replies = replies
        self.retire = retire
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard operationID == "storage" else {
            let (response, content) = try await server.send(
                request, body: body, baseURL: baseURL, operationID: operationID
            )
            guard operationID == "downloadDocument", response.status == .ok, let content else {
                return (response, content)
            }
            // Each successful synthetic signing returns a distinguishable short-lived URL; no real token.
            let bytes = try await Data(collecting: content, upTo: 4096)
            guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  var data = envelope["data"] as? [String: Any],
                  let url = data["signedUrl"] as? String
            else { throw URLError(.cannotParseResponse) }
            signedLinks += 1
            data["signedUrl"] = url + "&sample=\(signedLinks)"
            envelope["data"] = data
            return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
        }
        calls += 1
        storagePaths.append(request.path ?? "")
        accountCredentialsSeen = accountCredentialsSeen || request.headerFields[.authorization] != nil
            || request.headerFields[.cookie] != nil
        if let retire {
            _ = await retire.signOut()
        }
        guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
        let reply = replies.removeFirst()
        var headers: HTTPFields = [.contentType: reply.type]
        headers[.contentLength] = reply.length
        return (.init(status: .init(code: reply.status), headerFields: headers), HTTPBody(reply.data))
    }
}
