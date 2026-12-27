import CoreAuth
@testable import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Delivers the answer in tiny pieces, or swaps in frames written by the test.
private struct PiecedAnswers: ClientTransport {
    let server: PreviewServer
    let size: Int
    var frames: String?

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard operationID == "streamDina", response.status == .ok, let content else { return (response, content) }
        var bytes = try await [UInt8](Data(collecting: content, upTo: 1 << 20))
        if let frames {
            bytes = [UInt8](frames.utf8)
        }
        let pieces = stride(from: 0, to: bytes.count, by: size).map {
            bytes[$0 ..< min($0 + size, bytes.count)]
        }
        let stream = AsyncStream<ArraySlice<UInt8>> { continuation in
            pieces.forEach { continuation.yield($0) }
            continuation.finish()
        }
        return (response, HTTPBody(stream, length: .unknown, iterationBehavior: .single))
    }
}

/// Duplicates the first server record to exercise malformed list handling, without any live service.
private struct DuplicateDinaArtifacts: ClientTransport {
    let server: PreviewServer

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard operationID == "listDinaArtifacts", response.status == .ok, let content else {
            return (response, content)
        }
        let original = try await Data(collecting: content, upTo: 1 << 20)
        guard var envelope = try JSONSerialization.jsonObject(with: original) as? [String: Any],
              var data = envelope["data"] as? [String: Any],
              var artifacts = data["artifacts"] as? [[String: Any]], let first = artifacts.first
        else { throw APIProblem(.unreachable) }
        artifacts.append(first)
        data["artifacts"] = artifacts
        envelope["data"] = data
        let bytes = try JSONSerialization.data(withJSONObject: envelope)
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(bytes))
    }
}

/// Supplies malformed synthetic memory responses without changing the real generated request.
private struct MalformedDinaMemory: ClientTransport {
    enum Mode: Sendable, Equatable {
        case duplicate, wrongScope, wrongReceipt
    }

    let server: PreviewServer
    let mode: Mode

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard ["listDinaMemories", "createDinaMemory"].contains(operationID),
              response.status == .ok, let content else { return (response, content) }
        let original = try await Data(collecting: content, upTo: 1 << 20)
        guard var envelope = try JSONSerialization.jsonObject(with: original) as? [String: Any],
              var data = envelope["data"] as? [String: Any] else { throw APIProblem(.unreachable) }
        let memories = data["memories"] as? [[String: Any]]
        if operationID == "listDinaMemories", var rows = memories, let first = rows.first {
            switch mode {
            case .duplicate: rows.append(first)
            case .wrongScope: rows[0]["scope"] = "company"
            case .wrongReceipt: break
            }
            data["memories"] = rows
        } else if operationID == "createDinaMemory", mode == .wrongReceipt {
            data["content"] = "Different instruction"
        }
        envelope["data"] = data
        return try (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

private struct FalseDinaEnvelope: ClientTransport {
    let server: PreviewServer
    let operation: String

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard operationID == operation, response.status == .ok, let content else { return (response, content) }
        let bytes = try await Data(collecting: content, upTo: 1 << 20)
        guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw APIProblem(.unreachable)
        }
        envelope["ok"] = false
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}

@Suite("Dina adapter")
struct DinaAPITests {
    private func signedIn(_ person: PreviewPerson = .owner) async throws -> SignedIn {
        try await SignedIn(person, server: PreviewServer(enabling: ["dina"]))
    }

    private func events(
        _ setup: SignedIn, prompt: String = "Hello", arabic: Bool = false, size: Int = 1, frames: String? = nil
    ) async throws -> [DinaStreamEvent] {
        let connection = try #require(ServerConnection.preview(setup.server))
        let api = LiveAPI(
            serverURL: connection.serverURL, network: connection.network, authorization: setup.session,
            transport: PiecedAnswers(server: setup.server, size: size, frames: frames)
        )
        var result: [DinaStreamEvent] = []
        for await event in api.dinaAnswer(setup.scope, .init(prompt: prompt, conversationID: nil, isArabic: arabic)) {
            result.append(event)
        }
        return result
    }

    private func text(_ events: [DinaStreamEvent]) -> String {
        events.compactMap {
            if case let .text(value) = $0 {
                return value
            }
            return nil
        }.joined()
    }

    @Test(arguments: [1, 3, 7, 4096])
    func anArabicAnswerSplitAnywhereArrivesWhole(size: Int) async throws {
        let setup = try await signedIn()
        let found = try await events(setup, arabic: true, size: size)
        #expect(text(found) == "هذه **إجابة تجريبية**. لا يتغير أي شيء بدون تأكيدك.")
        #expect(found.last == .ended(.complete))
        #expect(found.count == 4)
    }

    private static let runID = UUID()
    private static let chatID = UUID()

    private static var meta: String {
        "event: meta\ndata: {\"runId\":\"\(runID.uuidString)\",\"conversationId\":\"\(chatID.uuidString)\"}\n\n"
    }

    @Test func unknownFramesAreSkippedAndAStreamWithoutAnEndIsCutOff() async throws {
        let setup = try await signedIn()
        let frames = Self.meta + """
        : keep-alive\n\nevent: proposal\ndata: {"anything":1}\n\n
        event: delta\ndata: {"runId":"\(Self.runID.uuidString)","text":"Half"}\n\n
        event: delta\ndata: {"text":" lost
        """
        let found = try await events(setup, frames: frames)
        #expect(found == [.started(runID: Self.runID, conversationID: Self.chatID), .text("Half"), .ended(.cutOff)])
    }

    @Test(arguments: [
        ("stop", DinaEnding.complete),
        ("cancelled", .stopped),
        ("length", .cutOff),
        ("content_filter", .refused(nil)),
    ])
    func eachDoneEndingIsTold(reason: String, ending: DinaEnding) async throws {
        let setup = try await signedIn()
        let frame = "event: done\ndata: {\"runId\":\"\(Self.runID.uuidString)\","
            + "\"conversationId\":\"\(Self.chatID.uuidString)\",\"finishReason\":\"\(reason)\"}\n\n"
        #expect(try await events(setup, size: 5, frames: Self.meta + frame) == [
            .started(runID: Self.runID, conversationID: Self.chatID), .ended(ending),
        ])
    }

    @Test(arguments: [
        ("service_unavailable", DinaEnding.cutOff),
        ("quota_exceeded", .overLimit(nil)),
    ])
    func eachErrorEndingIsTold(code: String, ending: DinaEnding) async throws {
        let setup = try await signedIn()
        let frame = """
        event: error\ndata: {"runId":"\(Self.runID.uuidString)","code":"\(code)","message":"x"}\n\n
        """
        #expect(try await events(setup, size: 5, frames: Self.meta + frame) == [
            .started(runID: Self.runID, conversationID: Self.chatID), .ended(ending),
        ])
    }

    @Test func aKnownFrameMustBelongToTheCurrentRunAndConversation() async throws {
        let setup = try await signedIn()
        let beforeMeta = """
        event: delta\ndata: {"runId":"\(Self.runID.uuidString)","text":"private"}\n\n
        """
        #expect(try await events(setup, frames: beforeMeta) == [.ended(.cutOff)])
        let foreignRun = """
        event: delta\ndata: {"runId":"\(UUID().uuidString)","text":"foreign"}\n\n
        """
        let foreignDone = "event: done\ndata: {\"runId\":\"\(Self.runID.uuidString)\","
            + "\"conversationId\":\"\(UUID().uuidString)\",\"finishReason\":\"stop\"}\n\n"
        for suffix in [foreignRun, foreignDone, Self.meta, "event: done\ndata: nonsense\n\n"] {
            #expect(try await events(setup, frames: Self.meta + suffix) == [
                .started(runID: Self.runID, conversationID: Self.chatID), .ended(.cutOff),
            ])
        }
        var frames = DinaFrames(expectedConversation: UUID())
        #expect(frames.accept(name: "meta", data: """
        {"runId":"\(Self.runID.uuidString)","conversationId":"\(Self.chatID.uuidString)"}
        """) == .ending(.cutOff))
    }

    @Test func refusalsBeforeTheAnswerKeepTheirReason() async throws {
        let setup = try await signedIn()
        await setup.server.failNext("/v1/dina/stream", .refused(status: 429, code: "rate_limited"))
        #expect(try await events(setup) == [.ended(.overLimit("The sample server refused this."))])
        await setup.server.failNext("/v1/dina/stream", .refused(status: 400, code: "validation_error"))
        #expect(try await events(setup) == [.ended(.refused("The sample server refused this."))])

        let employee = try await signedIn(.employee)
        guard case let .ended(.failed(problem)) = try await events(employee).first else {
            Issue.record("expected a refusal")
            return
        }
        #expect(problem.kind == .denied)
    }

    @Test func aBrokenOffRunCanBeCancelledWithTheRequiredKey() async throws {
        let setup = try await signedIn()
        let found = try await events(setup, prompt: "[cut]")
        guard case let .started(run, _) = found.first else {
            Issue.record("no run")
            return
        }
        #expect(found.last == .ended(.cutOff))
        #expect(await setup.api.cancelDinaRun(setup.scope, key: UUID(), runID: run) == .success(true))
        let again = await setup.api.cancelDinaRun(setup.scope, key: UUID(), runID: run)
        #expect(again.problemKind == .notFound)
    }

    @Test func aLostAnswerAddsOneMemoryForOneKey() async throws {
        let setup = try await signedIn()
        let key = UUID()
        await setup.server.failNext("/v1/dina/memories", .answerLost)
        let lost = await setup.api.addDinaMemory(setup.scope, key: key, text: "Likes tables")
        #expect(lost.problemKind == .unreachable)
        let checked = await setup.api.addDinaMemory(setup.scope, key: key, text: "Likes tables")
        #expect(checked.problemKind == .savedEarlier)
        let rows = try await setup.api.dinaMemories(setup.scope).get()
        #expect(rows.filter { $0.text == "Likes tables" }.count == 1)
    }

    @Test func memoryScopeQueryReturnsOnlyTheRequestedOwner() async throws {
        let setup = try await signedIn()
        let personal = try await setup.api.dinaMemories(setup.scope, filter: .personal).get()
        let company = try await setup.api.dinaMemories(setup.scope, filter: .company).get()
        let all = try await setup.api.dinaMemories(setup.scope, filter: .all).get()
        #expect(personal.count == 1 && personal.allSatisfy { $0.owner == .personal })
        #expect(company.count == 1 && company.allSatisfy { $0.owner == .company })
        #expect(Set(all.map(\.id)) == Set((personal + company).map(\.id)))
    }

    @Test func personalMemoryIDsAreIsolatedBetweenAuthorizedPreviewPeople() async throws {
        let owner = try await signedIn()
        let office = try await SignedIn(.office, server: owner.server)
        let text = "Owner-only synthetic memory"
        let id = try await owner.api.addDinaMemory(owner.scope, key: UUID(), text: text).get()
        let other = try await office.api.dinaMemories(office.scope, filter: .personal).get()
        #expect(other.allSatisfy { $0.id != id && $0.text != text })
        #expect(await office.api.deleteDinaMemory(office.scope, key: UUID(), id: id).problemKind == .notFound)
        let actual = try await owner.api.dinaMemories(owner.scope, filter: .personal).get()
        #expect(actual.contains { $0.id == id && $0.text == text })
    }

    @Test(arguments: [true, false])
    func malformedScopedMemoryCannotBecomeAnActionableList(duplicate: Bool) async throws {
        let setup = try await signedIn()
        let connection = try #require(ServerConnection.preview(setup.server))
        let api = LiveAPI(
            serverURL: connection.serverURL, network: connection.network, authorization: setup.session,
            transport: MalformedDinaMemory(server: setup.server, mode: duplicate ? .duplicate : .wrongScope)
        )
        let result = await api.dinaMemories(setup.scope, filter: .personal)
        #expect(result.problemKind == .unreachable)
    }

    @Test func memoryReceiptForDifferentTextIsNotConfirmation() async throws {
        let setup = try await signedIn()
        let connection = try #require(ServerConnection.preview(setup.server))
        let api = LiveAPI(
            serverURL: connection.serverURL, network: connection.network, authorization: setup.session,
            transport: MalformedDinaMemory(server: setup.server, mode: .wrongReceipt)
        )
        let result = await api.addDinaMemory(setup.scope, key: UUID(), text: "Remember this exact text")
        #expect(result.problemKind == .outcomeUnknown)
    }

    @Test(arguments: [
        ("text/csv", DinaFile.Kind.spreadsheet),
        ("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", .spreadsheet),
        ("Application/PDF; charset=UTF-8", .document),
        ("image/png", .image),
        ("audio/mpeg", .audio),
        ("video/mp4", .video),
        ("application/octet-stream", .other),
        ("", .other),
    ])
    func fileTypeIsDerivedFromTheServerMimeNotTheExtension(mime: String, kind: DinaFile.Kind) {
        let file = DinaFile(
            id: UUID(), name: "misleading.pdf", mimeType: mime, mediaKind: "unknown",
            byteSize: 10, state: "quarantined", createdAt: .now
        )
        #expect(file.kind == kind && !file.isReady)
    }

    @Test(arguments: ["listDinaConversations", "listDinaMemories", "listDinaAutomations", "listDinaArtifacts"])
    func anUnsuccessfulEnvelopeNeverBecomesAnActionableList(operation: String) async throws {
        let setup = try await signedIn()
        let connection = try #require(ServerConnection.preview(setup.server))
        let api = LiveAPI(
            serverURL: connection.serverURL, network: connection.network, authorization: setup.session,
            transport: FalseDinaEnvelope(server: setup.server, operation: operation)
        )
        let problem: APIProblem.Kind? = switch operation {
        case "listDinaConversations": await api.dinaConversations(setup.scope).problemKind
        case "listDinaMemories": await api.dinaMemories(setup.scope).problemKind
        case "listDinaAutomations": await api.dinaAutomations(setup.scope).problemKind
        default: await api.dinaFiles(setup.scope).problemKind
        }
        #expect(problem == .unreachable)
    }

    @Test func anUnsuccessfulMemoryEnvelopeDoesNotConfirmAnActualWrite() async throws {
        let setup = try await signedIn()
        let connection = try #require(ServerConnection.preview(setup.server))
        let api = LiveAPI(
            serverURL: connection.serverURL, network: connection.network, authorization: setup.session,
            transport: FalseDinaEnvelope(server: setup.server, operation: "createDinaMemory")
        )
        let text = "Exact private note"
        let result = await api.addDinaMemory(setup.scope, key: UUID(), text: text)
        #expect(result.problemKind == .outcomeUnknown)
        let rows = try await setup.api.dinaMemories(setup.scope, filter: .personal).get()
        #expect(rows.filter { $0.text == text && $0.kind == "context" && $0.sensitivity == "summary" }.count == 1)
    }

    @Test func fileDownloadChecksCurrentMetadataAndExactBoundedBytes() async throws {
        let setup = try await signedIn()
        let row = try #require(try await setup.api.dinaFiles(setup.scope).get().first)
        #expect(row.canPreview)
        let payload = try await setup.api.downloadedDinaArtifact(setup.scope, file: row).get()
        #expect(payload.data.count == row.byteSize && payload.contentType == "application/pdf")
        let wrong = DinaFile(
            id: row.id, name: row.name, mimeType: row.mimeType, mediaKind: row.mediaKind,
            byteSize: row.byteSize + 1, state: row.state, createdAt: row.createdAt
        )
        #expect(await setup.api.downloadedDinaArtifact(setup.scope, file: wrong).problemKind == .unreachable)
        let unknown = DinaFile(
            id: row.id, name: row.name, mimeType: row.mimeType, mediaKind: row.mediaKind,
            byteSize: row.byteSize, state: "ready", createdAt: row.createdAt
        )
        #expect(!unknown.isReady && !unknown.canPreview)
        let before = await setup.server.requests
        #expect(await setup.api.downloadedDinaArtifact(setup.scope, file: unknown).problemKind == .denied)
        #expect(await setup.server.requests == before)
    }

    @Test func duplicateArtifactIDsNeverBecomeTwoSelectableRows() async throws {
        let setup = try await signedIn()
        let connection = try #require(ServerConnection.preview(setup.server))
        let api = LiveAPI(
            serverURL: connection.serverURL, network: connection.network, authorization: setup.session,
            transport: DuplicateDinaArtifacts(server: setup.server)
        )
        let result = await api.dinaFiles(setup.scope)
        #expect(result.problemKind == .unreachable)
    }

    @Test func onlyACheckedFileIsReadyAndItsBytesArrive() async throws {
        let setup = try await signedIn()
        let files = try await setup.api.dinaFiles(setup.scope).get()
        #expect(files.map(\.isReady) == [true, false])
        #expect(files.map(\.mimeType) == ["application/pdf", "application/pdf"])
        #expect(files.map(\.mediaKind) == ["pdf", "pdf"])
        #expect(files.map(\.kind) == [.document, .document])
        let link = try await setup.api.dinaFileLink(setup.scope, id: files[0].id).get()
        #expect(try await setup.api.documentData(setup.scope, link).get().starts(with: Data("%PDF".utf8)))
    }
}

private extension Result where Failure == APIProblem {
    var problemKind: APIProblem.Kind? {
        if case let .failure(problem) = self {
            return problem.kind
        }
        return nil
    }
}
