import CoreAuth
import Foundation

/// The bundle ids the server accepts a push address for.
public enum PushAppID: String, Sendable, Equatable {
    case production = "space.thefive.hr"
    case staging = "space.thefive.hr.staging"
}

public struct PushTokenRegistration: Sendable, Equatable {
    /// Stable for one install. It is not a secret.
    public let deviceID: UUID
    public let appID: PushAppID
    public let token: String
    public let build: Int
    /// `en` or `ar`.
    public let locale: String

    public init(deviceID: UUID, appID: PushAppID, token: String, build: Int, locale: String) {
        self.deviceID = deviceID
        self.appID = appID
        self.token = token
        self.build = build
        self.locale = locale == "ar" ? "ar" : "en"
    }
}

/// The data part of a push message.
public struct PushPayload: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case leave
        case attendance
        case payroll
        case hiring
        case approval
        case permissionsUpdated
        case other(String)
    }

    public let id: String
    public let kind: Kind

    public init?(userInfo: [AnyHashable: Any]) {
        guard let id = (userInfo["id"] as? String).nonBlank, let type = (userInfo["type"] as? String).nonBlank
        else { return nil }
        self.id = id
        let known = Components.Schemas.PushDataPayload._typePayload(rawValue: type)
        kind = switch known {
        case .leave: .leave
        case .attendance: .attendance
        case .payroll: .payroll
        case .hiring: .hiring
        case .approval: .approval
        case .permissions_updated: .permissionsUpdated
        case nil: .other(type)
        }
    }
}

public extension LiveAPI {
    func registerPushToken(
        _ scope: SessionScope, key: UUID, registration: PushTokenRegistration
    ) async -> Result<Bool, APIProblem> {
        let body = Components.Schemas.RegisterPushTokenRequest(
            deviceId: registration.deviceID.uuidString.lowercased(), platform: .ios,
            appId: registration.appID == .production
                ? .space_period_thefive_period_hr : .space_period_thefive_period_hr_period_staging,
            fcmToken: registration.token, appVersionCode: registration.build,
            locale: registration.locale == "ar" ? .ar : .en
        )
        return await write(scope, key: key) { client, header in
            _ = try await client.registerPushToken(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(body)
            ).ok.body.json
            return true
        }
    }

    /// This route takes no key.
    func deletePushToken(_ scope: SessionScope, deviceID: UUID) async -> Result<Bool, APIProblem> {
        await write(scope, key: UUID()) { client, _ in
            _ = try await client.deletePushToken(path: .init(deviceId: deviceID.uuidString.lowercased())).ok.body.json
            return true
        }
    }
}
