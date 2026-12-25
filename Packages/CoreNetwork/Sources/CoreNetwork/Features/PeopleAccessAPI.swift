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
}

public enum InviteDelivery: String, Sendable, CaseIterable {
    /// The server makes the link and the caller hands it over.
    case link
    case email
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
            let data = try await client.getPeopleIdSignin(path: .init(id: id.uuidString.lowercased())).ok.body.json.data
            guard try employeeUUID(data.employeeId) == id,
                  let status = PersonSignIn.Status(rawValue: data.status.rawValue)
            else { throw APIProblem(.unreachable) }
            return PersonSignIn(status: status, canInvite: data.can.invite)
        }
    }

    /// The route takes no key, so a lost answer is never sent again.
    func invitePerson(
        _ scope: SessionScope, id: UUID, _ delivery: InviteDelivery
    ) async -> Result<PersonInvite, APIProblem> {
        await writeOnce(scope) { client, _ in
            let data = try await client.postPeopleIdInvite(
                path: .init(id: id.uuidString.lowercased()),
                body: .json(.init(send: delivery == .email ? .email : .link))
            ).ok.body.json.data
            if delivery == .link {
                guard let link = data.link.flatMap(URL.init(string:)) else { throw APIProblem(.unreachable) }
                return .link(link)
            }
            return switch data.email {
            case .sent: .emailSent
            case .not_sent: .emailNotSent
            case .unknown, nil: .emailUnknown
            }
        }
    }
}
