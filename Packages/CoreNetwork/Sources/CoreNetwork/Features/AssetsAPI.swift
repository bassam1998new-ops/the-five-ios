import CoreAuth
import Foundation

public enum AssetStatus: Sendable, Equatable, Hashable {
    case inStock, assigned, maintenance, retired
    case other(String)

    public static let known: [AssetStatus] = [.inStock, .assigned, .maintenance, .retired]

    init(_ text: String) {
        self = Self.known.first { $0.wireValue == text } ?? .other(text)
    }

    public var wireValue: String {
        switch self {
        case .inStock: "in_stock"
        case .assigned: "assigned"
        case .maintenance: "maintenance"
        case .retired: "retired"
        case let .other(text): text
        }
    }
}

/// The changes of custody, and the states each may start from.
public enum AssetMove: Sendable, Equatable {
    case assign(to: UUID)
    case giveBack
    case retire
    case unretire

    public func isAllowed(from status: AssetStatus) -> Bool {
        switch self {
        case .assign: status == .inStock
        case .giveBack: status == .assigned
        case .retire: status != .retired
        case .unretire: status == .retired
        }
    }
}

public struct Asset: Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    public let code: String?
    public let category: String?
    public let location: String?
    public let notes: String?
    public let status: AssetStatus
    public let holderID: UUID?
    public let assignedDay: String?
    public let returnedDay: String?
    public let stamp: String

    /// Equipment somebody still holds is never archived.
    public var canArchive: Bool {
        status != .assigned && holderID == nil
    }
}

public struct AssetList: Sendable, Equatable {
    public let assets: [Asset]
    public let canManage: Bool
    /// The server stops at a hundred assets and offers no next page.
    public let isTruncated: Bool
}

public struct AssetFields: Sendable, Equatable {
    public let name: String
    public let code: String
    public let category: String
    public let location: String
    public let notes: String

    public init(name: String, code: String, category: String, location: String, notes: String) {
        self.name = name
        self.code = code
        self.category = category
        self.location = location
        self.notes = notes
    }
}

public extension LiveAPI {
    func assets(
        _ scope: SessionScope, status: AssetStatus?, category: String? = nil, assignedEmployeeID: UUID? = nil
    ) async -> Result<AssetList, APIProblem> {
        await read(scope) { client in
            let data = try await client.listAssets(query: .init(
                status: status?.wireValue, category: category,
                assignedEmployeeId: assignedEmployeeID?.uuidString.lowercased(), limit: 100
            ))
            .ok.body.json.data
            let assets = try data.assets.map { item in
                try Asset(
                    id: AttendanceWire.id(item.id), name: item.name, code: WorkToolsWire.text(item.code),
                    category: WorkToolsWire.text(item.category), location: WorkToolsWire.text(item.location),
                    notes: WorkToolsWire.text(item.notes), status: AssetStatus(item.status),
                    holderID: item.assignedEmployeeId.map { try AttendanceWire.id($0) },
                    assignedDay: DocumentsWire.day(item.assignedAt), returnedDay: DocumentsWire.day(item.returnedAt),
                    stamp: item.updatedAt
                )
            }
            guard Set(assets.map(\.id)).count == assets.count, assets.count <= 100,
                  assets.allSatisfy({ item in
                      (status == nil || item.status == status)
                          && (category == nil || item.category == category)
                          && (assignedEmployeeID == nil || item.holderID == assignedEmployeeID)
                  }) else { throw APIProblem(.unreachable) }
            return AssetList(assets: assets, canManage: data.canManage, isTruncated: assets.count == 100)
        }
    }

    /// A new asset starts in stock; handing it out is its own step.
    func createAsset(_ scope: SessionScope, key: UUID = UUID(),
                     _ fields: AssetFields) async -> Result<UUID, APIProblem>
    {
        await write(scope, key: key) { client, key in
            let data = try await client.createAsset(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                name: fields.name, code: WorkToolsWire.text(fields.code),
                category: WorkToolsWire.text(fields.category), location: WorkToolsWire.text(fields.location),
                notes: WorkToolsWire.text(fields.notes), status: .in_stock
            ))).created.body.json.data
            return try AttendanceWire.id(data.id)
        }
    }

    func updateAsset(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, stamp: String, _ fields: AssetFields
    ) async -> Result<UUID, APIProblem> {
        let optional = [
            "code": fields.code, "category": fields.category, "location": fields.location, "notes": fields.notes,
        ]
        return await changeAsset(scope, key: key, id, .init(
            name: fields.name, code: WorkToolsWire.text(fields.code),
            category: WorkToolsWire.text(fields.category), location: WorkToolsWire.text(fields.location),
            notes: WorkToolsWire.text(fields.notes), expectedUpdatedAt: stamp
        ), nulls: Set(optional.filter { WorkToolsWire.text($0.value) == nil }.keys))
    }

    func moveAsset(
        _ scope: SessionScope, key: UUID = UUID(), id: UUID, stamp: String, _ move: AssetMove, now: Date = Date()
    ) async -> Result<UUID, APIProblem> {
        let body: Components.Schemas.UpdateAssetRequest = switch move {
        case let .assign(holder):
            .init(status: .assigned, assignedEmployeeId: holder.uuidString.lowercased(), expectedUpdatedAt: stamp)
        case .giveBack: .init(status: .in_stock, returnedAt: now, expectedUpdatedAt: stamp)
        case .retire: .init(status: .retired, expectedUpdatedAt: stamp)
        case .unretire: .init(status: .in_stock, expectedUpdatedAt: stamp)
        }
        // Leaving `assigned` ends the custody, and the server keeps the holder unless told otherwise.
        let nulls: Set<String> = if case .assign = move { [] } else { ["assignedEmployeeId"] }
        return await changeAsset(scope, key: key, id, body, nulls: nulls)
    }

    func archiveAsset(_ scope: SessionScope, key: UUID = UUID(), id: UUID,
                      stamp: String) async -> Result<UUID, APIProblem>
    {
        await changeAsset(scope, key: key, id, .init(archived: true, expectedUpdatedAt: stamp))
    }
}

extension LiveAPI {
    private func changeAsset(
        _ scope: SessionScope, key: UUID, _ id: UUID, _ body: Components.Schemas.UpdateAssetRequest,
        nulls: Set<String> = []
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, key in
            let data = try await ExplicitNull.sending(nulls) {
                try await client.updateAsset(
                    path: .init(id: id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: key),
                    body: .json(body)
                ).ok.body.json.data
            }
            let receipt = try AttendanceWire.id(data.id)
            guard receipt == id else { throw APIProblem(.outcomeUnknown) }
            return receipt
        }
    }
}
