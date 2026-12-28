import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public struct DinaConversation: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let updatedAt: Date
}

public struct DinaMessage: Sendable, Equatable, Identifiable {
    public enum Author: Sendable, Equatable { case person, dina }

    public let id: UUID
    public let author: Author
    public let text: String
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
        ["ready", "accepted", "extracting", "extracted"].contains(state)
    }
}

public extension LiveAPI {
    func dinaConversations(_ scope: SessionScope) async -> Result<[DinaConversation], APIProblem> {
        await read(scope) { client in
            let data = try await client.listDinaConversations().ok.body.json.data
            return try data.conversations.map { item in
                try DinaConversation(
                    id: employeeUUID(item.id), title: item.title, updatedAt: employeeInstant(item.updatedAt)
                )
            }
        }
    }

    func dinaMessages(_ scope: SessionScope, conversationID: UUID) async -> Result<[DinaMessage], APIProblem> {
        await read(scope) { client in
            let data = try await client.getDinaConversation(path: .init(id: DinaWire.text(conversationID)))
                .ok.body.json.data
            guard try employeeUUID(data.conversation.id) == conversationID else { throw APIProblem(.unreachable) }
            // Other roles are the server's own instructions to the model, never part of the chat.
            return try data.messages.filter { ["user", "assistant"].contains($0.role) }.map { item in
                try DinaMessage(
                    id: employeeUUID(item.id), author: item.role == "user" ? .person : .dina, text: item.content
                )
            }
        }
    }

    func deleteDinaConversation(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, _ in
            let data = try await client.deleteDinaConversation(path: .init(id: DinaWire.text(id))).ok.body.json.data
            return try DinaWire.same(data.id, id)
        }
    }

    func dinaLimits(_ scope: SessionScope) async -> Result<DinaLimits, APIProblem> {
        await read(scope) { client in
            let data = try await client.getDinaLimits().ok.body.json.data
            return DinaLimits(
                dailyRemaining: data.dailyRemaining, monthlyCreditsRemaining: data.monthlyCreditsRemaining,
                isDailyLimitReached: data.isDailyLimitReached, isMonthlyLimitReached: data.isMonthlyLimitReached
            )
        }
    }

    func cancelDinaRun(_ scope: SessionScope, key: UUID, runID: UUID) async -> Result<Bool, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.cancelDinaRun(
                path: .init(id: DinaWire.text(runID)), headers: .init(Idempotency_hyphen_Key: header)
            ).ok.body.json.data
            _ = try DinaWire.same(data.runId, runID)
            return data.cancelled
        }
    }

    func dinaMemories(
        _ scope: SessionScope, filter: DinaMemoryScope = .all
    ) async -> Result<[DinaMemory], APIProblem> {
        await read(scope) { client in
            let data = try await client.listDinaMemories(query: .init(scope: filter.rawValue)).ok.body.json.data
            let memories = try data.memories.map { item in
                try DinaMemory(
                    id: employeeUUID(item.id), owner: item.scope == .company ? .company : .personal,
                    kind: employeeText(item.kind), text: employeeText(item.content),
                    expiresAt: employeeInstant(item.expiresAt), updatedAt: employeeInstant(item.updatedAt)
                )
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
            let data = try await client.createDinaMemory(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(content: text, scope: .personal))
            ).ok.body.json.data
            guard data.scope == .personal, data.content == text else { throw APIProblem(.outcomeUnknown) }
            return try employeeUUID(data.id)
        }
    }

    func deleteDinaMemory(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, _ in
            let data = try await client.deleteDinaMemory(path: .init(id: DinaWire.text(id))).ok.body.json.data
            guard data.deleted else { throw APIProblem(.outcomeUnknown) }
            return try DinaWire.same(data.id, id)
        }
    }

    func dinaAutomations(_ scope: SessionScope) async -> Result<DinaAutomations, APIProblem> {
        await read(scope) { client in
            let data = try await client.listDinaAutomations().ok.body.json.data
            let items = try data.automations.map { item in
                let state: DinaAutomation.State = switch item.state {
                case "active": .active
                case "paused": .paused
                default: .other(item.state)
                }
                return try DinaAutomation(
                    id: employeeUUID(item.id), name: item.name, state: state, trigger: item.triggerKind,
                    lastRunAt: item.lastRunAt.map(employeeInstant), lastRunStatus: item.lastRunStatus,
                    nextRunAt: item.nextRunAt.map(employeeInstant), canPause: item.canPause
                )
            }
            return DinaAutomations(items: items, canManage: data.canManage)
        }
    }

    /// Turning an automation on or running it is done on the website, so pausing is the one change here.
    func pauseDinaAutomation(_ scope: SessionScope, key: UUID, id: UUID) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.actOnDinaAutomation(
                path: .init(id: DinaWire.text(id)), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(action: .pause))
            ).ok.body.json.data
            guard data.action == .pause else { throw APIProblem(.unreachable) }
            return try DinaWire.same(data.id, id)
        }
    }

    func dinaFiles(_ scope: SessionScope) async -> Result<[DinaFile], APIProblem> {
        await read(scope) { client in
            let data = try await client.listDinaArtifacts().ok.body.json.data
            let files = try data.artifacts.map { item in
                try DinaFile(
                    id: employeeUUID(item.id), name: employeeText(item.name), mimeType: item.mimeType,
                    mediaKind: item.mediaKind, byteSize: item.byteSize,
                    state: item.state, createdAt: employeeInstant(item.createdAt)
                )
            }
            guard Set(files.map(\.id)).count == files.count else { throw APIProblem(.unreachable) }
            return files
        }
    }

    /// The bytes are then read with `documentData`, like any other stored file.
    func dinaFileLink(_ scope: SessionScope, id: UUID) async -> Result<DocumentLink, APIProblem> {
        await read(scope) { client in
            let data = try await client.downloadDinaArtifact(path: .init(id: DinaWire.text(id))).ok.body.json.data
            _ = try DinaWire.same(data.id, id)
            guard let url = URL(string: data.downloadUrl) else { throw APIProblem(.unreachable) }
            return DocumentLink(url: url, filename: data.name)
        }
    }
}

enum DinaWire {
    static func text(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }

    /// A receipt for another record confirms nothing.
    static func same(_ text: String, _ id: UUID) throws -> UUID {
        guard try employeeUUID(text) == id else { throw APIProblem(.unreachable) }
        return id
    }
}
