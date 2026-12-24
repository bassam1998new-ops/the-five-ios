import CoreAuth
import Foundation

/// One of the person's own requests that is still waiting.
public struct AccessRequestItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let section: String
    public let status: String
    public let note: String?
    public let createdAt: Date
    /// How many people can decide it.
    public let grantorCount: Int
}

public struct AccessAskDraft: Sendable, Equatable {
    public static let noteLimit = 140

    public let section: String
    public let note: String?

    public init(section: String, note: String?) {
        self.section = section
        self.note = note
    }
}

public struct AccessRequestReceipt: Sendable, Equatable {
    public let id: String
    public let section: String
    public let grantorCount: Int

    public init(id: String, section: String, grantorCount: Int) {
        self.id = id
        self.section = section
        self.grantorCount = grantorCount
    }
}

public extension LiveAPI {
    func pendingAccessRequests(_ scope: SessionScope) async -> Result<[AccessRequestItem], APIProblem> {
        await read(scope) { client in
            try await client.listPendingAccessRequests().ok.body.json.data.requests.map { row in
                guard row.grantorCount >= 0 else { throw APIProblem(.unreachable) }
                return try AccessRequestItem(
                    id: employeeText(row.id), section: employeeText(row.section), status: employeeText(row.status),
                    note: peopleOptional(row.note), createdAt: employeeInstant(row.createdAt),
                    grantorCount: row.grantorCount
                )
            }
        }
    }

    /// Never sent again by itself. After a lost answer, read the pending list before sending again.
    func createAccessRequest(
        _ scope: SessionScope, _ draft: AccessAskDraft
    ) async -> Result<AccessRequestReceipt, APIProblem> {
        await writeOnce(scope) { client, key in
            let data = try await client.createAccessRequest(
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                    section: draft.section,
                    note: draft.note
                ))
            ).ok.body.json.data
            guard data.section == draft.section, data.grantorCount >= 0 else { throw APIProblem(.unreachable) }
            return try AccessRequestReceipt(
                id: employeeText(data.id), section: data.section, grantorCount: data.grantorCount
            )
        }
    }
}
