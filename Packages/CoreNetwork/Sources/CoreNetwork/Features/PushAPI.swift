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
        case leaveRequested
        case leaveWithdrawn
        case leaveApproved
        case leaveRejected
        case leaveQuestion
        case leaveReplied
        case attendanceQuestion
        case attendanceApproved
        case attendanceRejected
        case hiring
        case payroll
        case leave
        case attendance
        case approval
        case permissionsUpdated
        case other(String)

        /// The contract's list of types is older than what the server sends, so the newer ones are read by name.
        init(_ type: String) {
            self = switch Components.Schemas.PushDataPayload._typePayload(rawValue: type) {
            case .leave: .leave
            case .attendance: .attendance
            case .payroll: .payroll
            case .hiring: .hiring
            case .approval: .approval
            case .permissions_updated: .permissionsUpdated
            case nil:
                switch type {
                case "leave_requested": .leaveRequested
                case "leave_withdrawn": .leaveWithdrawn
                case "leave_approved": .leaveApproved
                case "leave_rejected": .leaveRejected
                case "leave_question": .leaveQuestion
                case "leave_replied": .leaveReplied
                case "attendance_question": .attendanceQuestion
                case "attendance_approved": .attendanceApproved
                case "attendance_rejected": .attendanceRejected
                default: .other(type)
                }
            }
        }
    }

    public let id: String
    public let kind: Kind

    public init?(userInfo: [AnyHashable: Any]) {
        guard let id = (userInfo["id"] as? String).nonBlank, let type = (userInfo["type"] as? String).nonBlank
        else { return nil }
        self.id = id
        kind = Kind(type)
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
