import CoreAuth
import Foundation

public struct AccountProfile: Sendable, Equatable {
    public struct EmergencyContact: Sendable, Equatable {
        public let name: String?
        public let phone: String?
    }

    public enum PaymentMethod: Sendable, Equatable {
        case bank
        case cash
        case wallet
        case card
        case instapay
        case other(String)

        init(_ raw: String) {
            self = switch raw.lowercased() {
            case "bank", "bank_transfer": .bank
            case "cash": .cash
            case "wallet": .wallet
            case "visa", "card": .card
            case "instapay": .instapay
            default: .other(raw)
            }
        }
    }

    public let name: String
    public let email: String?
    public let phone: String?
    public let position: String?
    public let department: String?
    public let managerName: String?
    /// A calendar day, `yyyy-MM-dd`.
    public let startDate: String?
    public let code: String?
    public let emergencyContact: EmergencyContact?
    /// These three are the person's own to change.
    public let preferredName: String?
    public let homeAddress: String?
    public let emergencyRelationship: String?
    public let paymentMethod: PaymentMethod?
    /// Already masked by the server. The full number is never sent.
    public let maskedAccount: String?

    init(_ data: Components.Schemas.ProfileResponse.dataPayload) throws {
        if let day = data.startDate.nonBlank, !ServerDate.isDay(day) {
            throw APIProblem(.unreachable)
        }
        guard let name = Optional(data.name).nonBlank else { throw APIProblem(.unreachable) }
        self.name = name
        email = data.email.nonBlank
        phone = data.phone.nonBlank
        position = data.position.nonBlank
        department = data.department.nonBlank
        managerName = data.managerName.nonBlank
        startDate = data.startDate.nonBlank
        code = data.code.nonBlank
        let contact = data.emergencyContact.map {
            EmergencyContact(name: $0.name.nonBlank, phone: $0.phone.nonBlank)
        }
        emergencyContact = contact?.name == nil && contact?.phone == nil ? nil : contact
        preferredName = data.preferredName.nonBlank
        homeAddress = data.homeAddress.nonBlank
        emergencyRelationship = data.emergencyRelationship.nonBlank
        paymentMethod = data.paymentMethod.nonBlank.map(PaymentMethod.init)
        maskedAccount = data.account.nonBlank
    }
}

/// A detail left out is kept. An empty one is cleared.
public struct ProfileDetails: Sendable, Equatable {
    public let preferredName: String?
    public let homeAddress: String?
    public let emergencyRelationship: String?

    public init(preferredName: String? = nil, homeAddress: String? = nil, emergencyRelationship: String? = nil) {
        self.preferredName = preferredName
        self.homeAddress = homeAddress
        self.emergencyRelationship = emergencyRelationship
    }
}

/// One change at a time: the phone, the emergency contact as a pair, or the person's own details.
public enum ProfileChange: Sendable, Equatable {
    case phone(String)
    case emergencyContact(name: String, phone: String)
    case details(ProfileDetails)
}

public struct ProfileReceipt: Sendable, Equatable {
    public let changed: Bool
}

public struct AccountSession: Sendable, Equatable, Identifiable {
    public let id: String
    public let isCurrent: Bool
    public let signedInAt: Date?
    public let lastActiveAt: Date?
    public let userAgent: String?

    init(_ item: Components.Schemas.AccountSessionsResponse.dataPayload.sessionsPayloadPayload) throws {
        id = item.id
        isCurrent = item.current
        signedInAt = try ServerDate.optionalInstant(item.createdAt)
        lastActiveAt = try ServerDate.optionalInstant(item.updatedAt)
        userAgent = item.userAgent.nonBlank
    }
}

public struct AccountDeletionState: Sendable, Equatable {
    public enum Block: Sendable, Equatable {
        case founder
        case lastAdmin
        case lastMember
        /// The server says no without a reason this app knows.
        case unspecified
    }

    public let workspace: String
    public let block: Block?
    /// Server keys such as `sign_in`; the screen has its own words for each.
    public let removes: [String]
    public let keeps: [String]

    init(_ data: Components.Schemas.AccountDeletionStateResponse.dataPayload) {
        workspace = data.workspace
        removes = data.removes
        keeps = data.keeps
        block = switch data.blocked {
        case .founder: .founder
        case .last_admin: .lastAdmin
        case .last_member: .lastMember
        case nil: data.canDelete ? nil : .unspecified
        }
    }
}

public struct AccountDeletionReceipt: Sendable, Equatable {
    public let removes: [String]
    public let keeps: [String]
}

public extension LiveAPI {
    /// `.notFound` means the signed-in account has no employee record.
    func ownProfile(_ scope: SessionScope) async -> Result<AccountProfile, APIProblem> {
        await read(scope) { client in try await AccountProfile(client.getOwnProfile().ok.body.json.data) }
    }

    func updateProfile(
        _ scope: SessionScope, key: UUID, change: ProfileChange
    ) async -> Result<ProfileReceipt, APIProblem> {
        let body: Components.Schemas.ProfileUpdateRequest = switch change {
        case let .phone(phone): .init(value1: .init(phone: phone))
        case let .emergencyContact(name, phone):
            .init(value2: .init(emergencyContact: .init(name: name, phone: phone)))
        case let .details(details):
            .init(value3: .init(
                preferredName: details.preferredName, homeAddress: details.homeAddress,
                emergencyRelationship: details.emergencyRelationship
            ))
        }
        return await write(scope, key: key) { client, header in
            let data = try await client.updateOwnProfile(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(body)
            ).ok.body.json.data
            return ProfileReceipt(changed: data.changed)
        }
    }

    func accountScopeIsCurrent(_ scope: SessionScope) async -> Bool {
        await authorization.owns(scope) && !Task.isCancelled
    }

    func accountSessions(_ scope: SessionScope) async -> Result<[AccountSession], APIProblem> {
        await read(scope) { client in
            let sessions = try await client.listAccountSessions().ok.body.json.data.sessions.map(AccountSession.init)
            guard sessions.filter(\.isCurrent).map(\.id) == [scope.sessionID],
                  Set(sessions.map(\.id)).count == sessions.count,
                  sessions.allSatisfy({ Optional($0.id).nonBlank == $0.id })
            else { throw APIProblem(.unreachable) }
            return sessions
        }
    }

    /// This route takes no key. Sending it twice cannot do more than sending it once.
    func signOutSession(_ scope: SessionScope, id: String) async -> Result<Bool, APIProblem> {
        guard Optional(id).nonBlank == id else { return .failure(APIProblem(.denied)) }
        if id == scope.sessionID {
            // A current device requires the separate sign-out action, not a device-list revocation.
            let isCurrent = await accountScopeIsCurrent(scope)
            return .failure(APIProblem(isCurrent ? .conflict : .denied))
        }
        return await write(scope, key: UUID()) { client, _ in
            let receipt = try await client.revokeAccountSession(path: .init(id: id)).ok.body.json.data
            guard receipt.revoked, receipt.sessionId == id else { throw APIProblem(.unreachable) }
            return true
        }
    }

    /// How many other devices were signed out. This one stays signed in.
    func signOutOtherSessions(_ scope: SessionScope, key: UUID) async -> Result<Int, APIProblem> {
        await write(scope, key: key) { client, header in
            let receipt = try await client.signOutAllOtherSessions(headers: .init(Idempotency_hyphen_Key: header))
                .ok.body.json.data
            guard receipt.keptCurrent, receipt.signedOutCount >= 0 else { throw APIProblem(.unreachable) }
            return receipt.signedOutCount
        }
    }

    func accountDeletionState(_ scope: SessionScope) async -> Result<AccountDeletionState, APIProblem> {
        await read(scope) { client in
            try await AccountDeletionState(client.getAccountDeletionState().ok.body.json.data)
        }
    }

    func deleteAccount(_ scope: SessionScope, key: UUID) async -> Result<AccountDeletionReceipt, APIProblem> {
        await write(scope, key: key) { client, header in
            let data = try await client.deleteOwnAccount(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(.init(confirm: .DELETE))
            ).ok.body.json.data
            return AccountDeletionReceipt(removes: data.removes, keeps: data.keeps)
        }
    }
}

extension ServerDate {
    /// Missing stays missing. A value that is present but unreadable fails the whole answer.
    static func optionalInstant(_ value: String?) throws -> Date? {
        guard let value else { return nil }
        guard let date = instant(value) else { throw APIProblem(.unreachable) }
        return date
    }
}

extension String? {
    var nonBlank: String? {
        guard let text = self?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

public extension LiveAPI {
    /// The address the person signs in with, as the server knows it.
    func ownEmail(_ scope: SessionScope) async -> Result<String?, APIProblem> {
        await read(scope) { client in
            let email = try await client.getSession(.init()).ok.body.json.data.email
            return Optional(email).nonBlank
        }
    }
}
