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

/// Somebody's request for one more section, waiting for this person to decide.
public struct WaitingAccessRequest: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let requesterName: String
    public let section: String
    public let reason: String?
    public let createdAt: Date
    /// False when the server says only the website can decide it.
    public let canDecideHere: Bool
}

public struct AccessDecision: Sendable, Equatable {
    public let id: UUID
    public let approve: Bool

    public init(id: UUID, approve: Bool) {
        self.id = id
        self.approve = approve
    }
}

public extension LiveAPI {
    func waitingAccessRequests(_ scope: SessionScope) async -> Result<[WaitingAccessRequest], APIProblem> {
        await read(scope) { client in
            let response = try await client.getAccessrequestsWaiting().ok.body.json
            guard response.ok else { throw APIProblem(.unreachable) }
            let requests = try response.data.requests.map { row in
                try WaitingAccessRequest(
                    id: employeeUUID(row.id), requesterName: employeeText(row.requesterName),
                    section: employeeText(row.section),
                    reason: peopleOptional(row.reason), createdAt: employeeInstant(row.createdAt),
                    canDecideHere: row.canDecideHere
                )
            }
            guard Set(requests.map(\.id)).count == requests.count else { throw APIProblem(.unreachable) }
            return requests
        }
    }

    /// Returns what the server saved: approved or not.
    func decideAccessRequest(
        _ scope: SessionScope, key: UUID, _ decision: AccessDecision
    ) async -> Result<Bool, APIProblem> {
        await write(scope, key: key) { client, header in
            let response = try await client.postAccessrequestsIdDecision(
                path: .init(id: decision.id.uuidString.lowercased()), headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(decision: decision.approve ? .approve : .decline))
            ).ok.body.json
            let data = response.data
            guard response.ok, try employeeUUID(data.id) == decision.id,
                  (data.status == .approved) == decision.approve
            else { throw APIProblem(.unreachable) }
            return decision.approve
        }
    }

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

    /// Only the original keyed command can confirm this request. A stored reply may lack details.
    func createAccessRequest(
        _ scope: SessionScope, key: UUID, _ draft: AccessAskDraft,
        whileAdmitted: @escaping @MainActor @Sendable () -> Bool = { true }
    ) async -> Result<AccessRequestReceipt, APIProblem> {
        await locallyAdmitted(whileAdmitted).write(scope, key: key) { client, header in
            let response = try await client.createAccessRequest(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(.init(
                    section: draft.section,
                    note: draft.note
                ))
            ).ok.body.json
            let data = response.data
            guard response.ok, data.section == draft.section, data.status == "pending",
                  (0 ... 9_007_199_254_740_991).contains(data.grantorCount)
            else { throw APIProblem(.unreachable) }
            return try AccessRequestReceipt(
                id: employeeText(data.id), section: data.section, grantorCount: data.grantorCount
            )
        }
    }
}
