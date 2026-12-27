import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public struct DinaConversation: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let createdAt: Date
    public let updatedAt: Date
}

public struct DinaMessage: Sendable, Equatable, Identifiable {
    public enum Author: Sendable, Equatable { case person, dina }

    public let id: UUID
    public let author: Author
    public let text: String
    public let createdAt: Date
}

/// What the server says is left. Nil means the server sets no limit, so none is shown.
public struct DinaLimits: Sendable, Equatable {
    public let dailyRemaining: Int?
    public let monthlyCreditsRemaining: Int?
    public let isDailyLimitReached: Bool
    public let isMonthlyLimitReached: Bool

    public var isReached: Bool {
        isDailyLimitReached || isMonthlyLimitReached
    }
}

/// The generated list endpoint's documented query values. No new access is granted by choosing a filter.
public enum DinaMemoryScope: String, CaseIterable, Hashable, Sendable {
    case all, personal, company
}

public struct DinaMemory: Sendable, Equatable, Identifiable {
    public enum Owner: Sendable, Equatable { case personal, company }

    public let id: UUID
    public let owner: Owner
    public let kind: String
    public let text: String
    public let sensitivity: String
    public let createdAt: Date
    public let expiresAt: Date
    public let updatedAt: Date
}

public struct DinaAutomation: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable {
        case active, paused
        case other(String)
    }

    public let id: UUID
    public let name: String
    public let state: State
    public let trigger: String
    public let lastRunAt: Date?
    public let lastRunStatus: String?
    public let nextRunAt: Date?
    public let updatedAt: Date
    public let workflowKey: String
    /// The server's answer to whether this person may pause this one now.
    public let canPause: Bool
}

public struct DinaAutomations: Sendable, Equatable {
    public let items: [DinaAutomation]
    public let canManage: Bool
}

public struct DinaFile: Sendable, Equatable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case document, spreadsheet, image, audio, video, other
    }

    public let id: UUID
    public let name: String
    public let mimeType: String
    public let mediaKind: String
    public let byteSize: Int
    public let state: String
    public let createdAt: Date

    /// A display category from server-provided MIME metadata, never from a user-controlled extension.
    public var kind: Kind {
        let type = mimeType.components(separatedBy: ";")[0].trimmingCharacters(in: .whitespaces).lowercased()
        switch type {
        case "text/csv", "text/tab-separated-values", "application/vnd.ms-excel",
             "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
             "application/vnd.oasis.opendocument.spreadsheet":
            return .spreadsheet
        case "application/pdf", "application/msword", "text/plain",
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
             "application/vnd.ms-powerpoint",
             "application/vnd.openxmlformats-officedocument.presentationml.presentation",
             "application/vnd.oasis.opendocument.text", "application/rtf", "text/rtf":
            return .document
        default:
            if type.hasPrefix("image/") {
                return .image
            }
            if type.hasPrefix("audio/") {
                return .audio
            }
            if type.hasPrefix("video/") {
                return .video
            }
            return .other
        }
    }

    /// Only files that passed the server's checks may be opened; anything unknown stays closed.
    public var isReady: Bool {
        ["accepted", "extracting", "extracted"].contains(state)
    }
}

public extension LiveAPI {
    func dinaConversations(_ scope: SessionScope) async -> Result<[DinaConversation], APIProblem> {
        await read(scope) { client in
            let response = try await client.listDinaConversations().ok.body.json
            guard response.ok, response.data.conversations.count <= 50 else { throw APIProblem(.unreachable) }
            let rows = try response.data.conversations.map { item in
                try DinaWire.conversation(
                    id: item.id, title: item.title, createdAt: item.createdAt, updatedAt: item.updatedAt
                )
            }
            guard Set(rows.map(\.id)).count == rows.count else { throw APIProblem(.unreachable) }
            return rows
        }
    }

    func dinaConversation(
        _ scope: SessionScope, id: UUID
    ) async -> Result<DinaConversationDetail, APIProblem> {
        await read(scope) { client in
            let response = try await client.getDinaConversation(path: .init(id: DinaWire.text(id))).ok.body.json
            guard response.ok, response.data.messages.count <= 200 else { throw APIProblem(.unreachable) }
            let data = response.data
            let record = try DinaWire.conversation(
                id: data.conversation.id, title: data.conversation.title,
                createdAt: data.conversation.createdAt, updatedAt: data.conversation.updatedAt
            )
            guard record.id == id else { throw APIProblem(.unreachable) }
            let identifiers = try data.messages.map { try employeeUUID($0.id) }
            guard Set(identifiers).count == identifiers.count else { throw APIProblem(.unreachable) }
            // The other roles are the server's own instructions, never part of the chat.
            let messages = try data.messages.filter { ["user", "assistant"].contains($0.role) }.map { item in
                try DinaMessage(
                    id: employeeUUID(item.id), author: item.role == "user" ? .person : .dina,
                    text: item.content, createdAt: employeeInstant(item.createdAt)
                )
            }
            return DinaConversationDetail(
                record: record, messages: messages, reachedServerBound: data.messages.count == 200
            )
        }
    }

    func dinaMessages(_ scope: SessionScope, conversationID: UUID) async -> Result<[DinaMessage], APIProblem> {
        await dinaConversation(scope, id: conversationID).map(\.messages)
    }

    func deleteDinaConversation(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, _ in
            let response = try await client.deleteDinaConversation(path: .init(id: DinaWire.text(id))).ok.body.json
            guard response.ok, response.data.deleted, let confirmed = try? DinaWire.same(response.data.id, id) else {
                throw APIProblem(.outcomeUnknown)
            }
            return confirmed
        }
    }

    func dinaLimits(_ scope: SessionScope) async -> Result<DinaLimits, APIProblem> {
        await read(scope) { client in
            let response = try await client.getDinaLimits().ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let data = response.data
            guard data.dailyRemaining.map({ $0 >= 0 }) != false,
                  data.monthlyCreditsRemaining.map({ $0 >= 0 }) != false else { throw APIProblem(.unreachable) }
            return DinaLimits(
                dailyRemaining: data.dailyRemaining, monthlyCreditsRemaining: data.monthlyCreditsRemaining,
                isDailyLimitReached: data.isDailyLimitReached, isMonthlyLimitReached: data.isMonthlyLimitReached
            )
        }
    }

    func cancelDinaRun(_ scope: SessionScope, key: UUID, runID: UUID) async -> Result<Bool, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.cancelDinaRun(
                path: .init(id: DinaWire.text(runID)), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json
            guard response.ok, (try? DinaWire.same(response.data.runId, runID)) != nil else {
                throw APIProblem(.outcomeUnknown)
            }
            return response.data.cancelled
        }
    }

    func dinaMemories(
        _ scope: SessionScope, filter: DinaMemoryScope = .all
    ) async -> Result<[DinaMemory], APIProblem> {
        await read(scope) { client in
            let response = try await client.listDinaMemories(query: .init(scope: filter.rawValue)).ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let memories = try response.data.memories.map { item in
                try DinaWire.memory(.init(
                    id: item.id, owner: item.scope == .company ? .company : .personal,
                    kind: item.kind, text: item.content, sensitivity: item.sensitivity,
                    createdAt: item.createdAt, expiresAt: item.expiresAt, updatedAt: item.updatedAt
                ))
            }
            guard Set(memories.map(\.id)).count == memories.count,
                  memories.allSatisfy({ filter == .all || (filter == .personal && $0.owner == .personal)
                          || (filter == .company && $0.owner == .company) })
            else { throw APIProblem(.unreachable) }
            return memories
        }
    }

    /// Only the person's own memories are added here: the server does not say who may add company ones.
    func addDinaMemory(_ scope: SessionScope, key: UUID, text: String) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.createDinaMemory(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(content: text, scope: .personal, kind: "context"))
            ).ok.body.json
            let data = response.data
            guard response.ok, data.scope == .personal, data.content == text,
                  data.kind == "context", data.sensitivity == "summary",
                  let receipt = try? DinaWire.memory(.init(
                      id: data.id, owner: .personal, kind: data.kind, text: data.content,
                      sensitivity: data.sensitivity, createdAt: data.createdAt,
                      expiresAt: data.expiresAt, updatedAt: data.updatedAt
                  ))
            else { throw APIProblem(.outcomeUnknown) }
            return receipt.id
        }
    }

    func deleteDinaMemory(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, _ in
            let response = try await client.deleteDinaMemory(path: .init(id: DinaWire.text(id))).ok.body.json
            guard response.ok, response.data.deleted, let exact = try? DinaWire.same(response.data.id, id) else {
                throw APIProblem(.outcomeUnknown)
            }
            return exact
        }
    }

    func dinaAutomations(_ scope: SessionScope) async -> Result<DinaAutomations, APIProblem> {
        await read(scope) { client in
            let response = try await client.listDinaAutomations().ok.body.json
            guard response.ok, response.data.automations.count <= 100 else { throw APIProblem(.unreachable) }
            let data = response.data
            let items = try data.automations.map { item in
                let state: DinaAutomation.State = switch item.state {
                case "active": .active
                case "paused": .paused
                default: .other(item.state)
                }
                return try DinaAutomation(
                    id: employeeUUID(item.id), name: item.name, state: state, trigger: item.triggerKind,
                    lastRunAt: item.lastRunAt.map(employeeInstant), lastRunStatus: item.lastRunStatus,
                    nextRunAt: item.nextRunAt.map(employeeInstant), updatedAt: employeeInstant(item.updatedAt),
                    workflowKey: item.workflowKey, canPause: data.canManage && item.canPause && state == .active
                )
            }
            guard Set(items.map(\.id)).count == items.count else { throw APIProblem(.unreachable) }
            return DinaAutomations(items: items, canManage: data.canManage)
        }
    }

    /// Turning an automation on or running it is done on the website, so pausing is the one change here.
    func pauseDinaAutomation(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.actOnDinaAutomation(
                path: .init(id: DinaWire.text(id)), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(action: .pause))
            ).ok.body.json
            let data = response.data
            guard response.ok, data.action == .pause, data.state == "paused", data.runId == nil,
                  let exact = try? DinaWire.same(data.id, id) else { throw APIProblem(.outcomeUnknown) }
            return exact
        }
    }

    func dinaFiles(_ scope: SessionScope) async -> Result<[DinaFile], APIProblem> {
        await read(scope) { client in
            let response = try await client.listDinaArtifacts().ok.body.json
            guard response.ok, response.data.artifacts.count <= 100 else { throw APIProblem(.unreachable) }
            let data = response.data
            let files = try data.artifacts.map { item in
                try DinaFile(
                    id: employeeUUID(item.id), name: employeeText(item.name), mimeType: item.mimeType,
                    mediaKind: item.mediaKind, byteSize: item.byteSize,
                    state: item.state, createdAt: employeeInstant(item.createdAt)
                )
            }
            guard Set(files.map(\.id)).count == files.count,
                  files.allSatisfy({ $0.byteSize >= 0 }) else { throw APIProblem(.unreachable) }
            return files
        }
    }

    /// The bytes are then read with `documentData`, like any other stored file.
    func dinaFileLink(_ scope: SessionScope, id: UUID) async -> Result<DocumentLink, APIProblem> {
        await read(scope) { client in
            let response = try await client.downloadDinaArtifact(path: .init(id: DinaWire.text(id))).ok.body.json
            let data = response.data
            _ = try DinaWire.same(data.id, id)
            guard response.ok, data.expiresInSeconds > 0, let url = DinaWire.signedURL(data.downloadUrl),
                  !data.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw APIProblem(.unreachable) }
            return DocumentLink(url: url, filename: data.name)
        }
    }
}

public struct DinaConversationDetail: Sendable, Equatable {
    public let record: DinaConversation
    public let messages: [DinaMessage]
    public let reachedServerBound: Bool
}

enum DinaWire {
    static func conversation(
        id: String, title: String, createdAt: String, updatedAt: String
    ) throws -> DinaConversation {
        let created = try employeeInstant(createdAt)
        let updated = try employeeInstant(updatedAt)
        guard updated >= created else { throw APIProblem(.unreachable) }
        return try DinaConversation(id: employeeUUID(id), title: title, createdAt: created, updatedAt: updated)
    }

    struct MemoryFields {
        let id: String
        let owner: DinaMemory.Owner
        let kind: String
        let text: String
        let sensitivity: String
        let createdAt: String
        let expiresAt: String
        let updatedAt: String
    }

    static func memory(_ fields: MemoryFields) throws -> DinaMemory {
        let created = try employeeInstant(fields.createdAt)
        let updated = try employeeInstant(fields.updatedAt)
        let expires = try employeeInstant(fields.expiresAt)
        guard updated >= created, expires > created else { throw APIProblem(.unreachable) }
        return try DinaMemory(
            id: employeeUUID(fields.id), owner: fields.owner, kind: employeeText(fields.kind),
            text: employeeText(fields.text), sensitivity: employeeText(fields.sensitivity),
            createdAt: created, expiresAt: expires, updatedAt: updated
        )
    }

    static func signedURL(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme == "https", parts.host?.isEmpty == false,
              parts.user == nil, parts.password == nil, parts.fragment == nil else { return nil }
        return parts.url
    }

    static func text(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }

    /// A receipt for another record confirms nothing.
    static func same(_ text: String, _ id: UUID) throws -> UUID {
        guard try employeeUUID(text) == id else { throw APIProblem(.unreachable) }
        return id
    }
}
