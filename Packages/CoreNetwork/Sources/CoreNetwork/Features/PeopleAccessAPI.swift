import CoreAuth
import Foundation

/// One person's sign-in to the app, and what the server lets this caller do about it now.
public struct PersonSignIn: Sendable, Equatable {
    public enum Status: String, Sendable, CaseIterable {
        case notInvited = "not_invited"
        case invited = "invited_pending"
        case connected
        case revoked
    }

    public let status: Status
    public let canInvite: Bool
    public let canResetSignIn: Bool
    public let canRemoveAccess: Bool
}

/// A change to a sign-in that already exists or is on its way.
public enum PersonAccessChange: String, Sendable, CaseIterable {
    case resetSignIn
    case removeAccess
}

public enum InviteDelivery: String, Sendable, CaseIterable {
    /// The server makes the link and the caller hands it over.
    case link
    case email
    /// A new link; the one sent before stops working.
    case newLink
}

public enum PersonInvite: Sendable, Equatable {
    /// A secret for the person who asked: shown, never kept.
    case link(URL)
    case emailSent
    case emailNotSent
    case emailUnknown
}

public extension LiveAPI {
    func personSignIn(_ scope: SessionScope, id: UUID) async -> Result<PersonSignIn, APIProblem> {
        await read(scope) { client in
            let response = try await client.getPeopleIdSignin(path: .init(id: id.uuidString.lowercased())).ok.body.json
            let data = response.data
            guard response.ok, data.orgId.lowercased() == scope.organizationID.lowercased(),
                  try employeeUUID(data.employeeId) == id,
                  let status = PersonSignIn.Status(rawValue: data.status.rawValue)
            else { throw APIProblem(.unreachable) }
            return PersonSignIn(
                status: status, canInvite: data.can.invite, canResetSignIn: data.can.resetSignIn,
                canRemoveAccess: data.can.removeAccess
            )
        }
    }

    /// The route takes no key, so a lost answer is never sent again.
    func invitePerson(
        _ scope: SessionScope, id: UUID, _ delivery: InviteDelivery
    ) async -> Result<PersonInvite, APIProblem> {
        await writeUnkeyed(scope) { client in
            let response = try await client.postPeopleIdInvite(
                path: .init(id: id.uuidString.lowercased()),
                body: .json(.init(
                    send: delivery == .email ? .email : .link, replace: delivery == .newLink ? true : nil
                ))
            ).ok.body.json
            let data = response.data
            guard response.ok, data.orgId.lowercased() == scope.organizationID.lowercased()
            else { throw APIProblem(.unreachable) }
            if delivery != .email {
                guard let raw = data.link, let parts = URLComponents(string: raw),
                      parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
                      parts.user == nil, parts.password == nil, let link = parts.url
                else { throw APIProblem(.unreachable) }
                return .link(link)
            }
            return switch data.email {
            case .sent: .emailSent
            case .not_sent: .emailNotSent
            case .unknown, nil: .emailUnknown
            }
        }
    }

    func changePersonAccess(
        _ scope: SessionScope, key: UUID, id: UUID, _ change: PersonAccessChange
    ) async -> Result<PersonAccessChange, APIProblem> {
        await write(scope, key: key) { client, header in
            let path = id.uuidString.lowercased()
            switch change {
            case .resetSignIn:
                _ = try await client.postPeopleIdSigninReset(
                    path: .init(id: path), headers: .init(Idempotency_hyphen_Key: header)
                ).ok.body.json
            case .removeAccess:
                _ = try await client.postPeopleIdSigninRemove(
                    path: .init(id: path), headers: .init(Idempotency_hyphen_Key: header)
                ).ok.body.json
            }
            return change
        }
    }
}
