import CoreAuth
import CoreContracts
import Foundation
import HTTPTypes
import OpenAPIRuntime

public enum CheckinPlaceState: Sendable, Equatable {
    case inside, uncertain, outside, stale, unavailable
}

public struct CheckinPlace: Sendable, Equatable {
    public let state: CheckinPlaceState
    public let distanceMeters: Double?
    public let accuracyMeters: Double?
    public let requiredAccuracyMeters: Double?
}

public enum CheckinProof: Sendable, Equatable {
    case location(DeviceFix)
    /// What the server gave back for a scanned office code.
    case officeCode(redemption: UUID)
}

/// What starts one attempt. A retry sends this exact value with the same key.
public struct CheckinDraft: Sendable, Equatable {
    public let kind: PunchKind
    public let reportedAt: Date
    public let proof: CheckinProof

    public init(kind: PunchKind, reportedAt: Date, proof: CheckinProof) {
        self.kind = kind
        self.reportedAt = reportedAt
        self.proof = proof
    }
}

public enum CheckinStart: Sendable, Equatable {
    case faceCheck(attempt: String, FaceSession)
    case processing(attempt: String)
}

public struct CheckinOutcome: Sendable, Equatable {
    public enum Status: String, Sendable, CaseIterable {
        case open, processing
        case waitingHR = "waiting_hr"
        case unverifiable, saved, approved, accepted, rejected, failed, expired
    }

    public let attemptID: String
    public let status: Status
    public let reason: String?
    public let shiftDate: String?

    public init(attemptID: String, status: Status, reason: String? = nil, shiftDate: String? = nil) {
        self.attemptID = attemptID
        self.status = status
        self.reason = reason
        self.shiftDate = shiftDate
    }

    /// Only these count as attendance.
    public var countsAsAttendance: Bool {
        [.saved, .approved, .accepted].contains(status)
    }
}

/// A check-in call that did not succeed, with the server's reason code when it gave one.
public struct CheckinRefusal: Error, Sendable, Equatable {
    public let problem: APIProblem
    public let code: String?
    public let feedbackCodes: [String]
    /// Only the canonical disabled route response, not an arbitrary operational refusal.
    public let isFeatureUnavailable: Bool

    public init(
        _ problem: APIProblem, code: String? = nil, feedbackCodes: [String] = [], isFeatureUnavailable: Bool = false
    ) {
        self.problem = problem
        self.code = code
        self.feedbackCodes = feedbackCodes
        self.isFeatureUnavailable = isFeatureUnavailable
    }
}

public extension LiveAPI {
    /// Read only. It proves nothing; the server checks the location again when an attempt starts.
    func previewCheckinLocation(_ scope: SessionScope, fix: DeviceFix) async -> Result<CheckinPlace, CheckinRefusal> {
        await checkin(scope) { client in
            let data = try await client.previewCheckinLocation(body: .json(.init(
                lat: fix.latitude, lng: fix.longitude, accuracyM: fix.accuracyMeters,
                fixAt: CheckinWire.text(fix.takenAt)
            ))).ok.body.json.data.assessment
            let state: CheckinPlaceState = switch data.status {
            case .inside: .inside
            case .uncertain: .uncertain
            case .outside: .outside
            case .stale: .stale
            case .unavailable: .unavailable
            }
            return CheckinPlace(
                state: state, distanceMeters: data.distanceM, accuracyMeters: data.accuracyM,
                requiredAccuracyMeters: data.requiredAccuracyM
            )
        }
    }

    func redeemOfficeCode(
        _ scope: SessionScope, code: String, kind: PunchKind
    ) async -> Result<UUID, CheckinRefusal> {
        await checkin(scope) { client in
            guard let kind = Components.Schemas.RedeemCheckinOfficeCodeRequest.kindPayload(rawValue: kind.rawValue)
            else { throw APIProblem(.invalid) }
            let data = try await client.redeemCheckinOfficeCode(body: .json(.init(code: code, kind: kind)))
                .ok.body.json.data
            return try AttendanceWire.id(data.redemptionId)
        }
    }

    /// `key` names the attempt. Sending it again with the same draft returns the same attempt.
    func startCheckin(
        _ scope: SessionScope, key: UUID, _ draft: CheckinDraft
    ) async -> Result<CheckinStart, CheckinRefusal> {
        await checkin(scope) { client in
            guard let kind = Components.Schemas.CreateCheckinAttemptRequest.kindPayload(rawValue: draft.kind.rawValue)
            else { throw APIProblem(.invalid) }
            var body = Components.Schemas.CreateCheckinAttemptRequest(
                kind: kind, clientReportedAt: CheckinWire.text(draft.reportedAt)
            )
            switch draft.proof {
            case let .location(fix):
                body.gps = .init(
                    lat: fix.latitude, lng: fix.longitude, accuracyM: fix.accuracyMeters,
                    fixAt: CheckinWire.text(fix.takenAt)
                )
            case let .officeCode(redemption):
                body.officeQrRedemptionId = redemption.uuidString.lowercased()
            }
            let data = try await client.createCheckinAttempt(
                headers: .init(Idempotency_hyphen_Key: key.uuidString.lowercased()), body: .json(body)
            ).ok.body.json.data
            guard let liveness = data.liveness else {
                guard data.status != nil else { throw APIProblem(.unreachable) }
                return .processing(attempt: data.attemptId)
            }
            let keys = liveness.credentials
            return try .faceCheck(attempt: data.attemptId, FaceSession(
                sessionID: liveness.sessionId, region: liveness.region, accessKeyID: keys.accessKeyId,
                secretAccessKey: keys.secretAccessKey, sessionToken: keys.sessionToken,
                expiration: AttendanceWire.instant(keys.expiration)
            ))
        }
    }

    /// Asks the server to read the face-check result itself.
    func confirmCheckin(_ scope: SessionScope, attempt: String) async -> Result<Void, CheckinRefusal> {
        await checkin(scope) { client in
            _ = try await client.confirmCheckinLiveness(path: .init(id: attempt)).ok.body.json.data
        }
    }

    /// Safe to repeat: the server records an attempt once.
    func commitCheckin(_ scope: SessionScope, attempt: String) async -> Result<CheckinOutcome, CheckinRefusal> {
        await checkin(scope) { client in
            let data = try await client.commitCheckinAttempt(path: .init(id: attempt)).ok.body.json.data.outcome
            return try CheckinWire.outcome(
                attempt: data.attemptId, status: data.status.rawValue, reason: data.reason, shiftDate: nil
            )
        }
    }

    func readCheckin(_ scope: SessionScope, attempt: String) async -> Result<CheckinOutcome, CheckinRefusal> {
        await checkin(scope) { client in
            let data = try await client.getCheckinAttempt(path: .init(id: attempt)).ok.body.json.data
            return try CheckinWire.outcome(
                attempt: data.outcome.attemptId, status: data.outcome.status.rawValue, reason: data.outcome.reason,
                shiftDate: data.shiftDate
            )
        }
    }
}

private extension LiveAPI {
    /// A refused token means the server did nothing, so one more send is safe once it is renewed.
    func checkin<Value: Sendable>(
        _ scope: SessionScope,
        _ operation: (Client) async throws -> Value
    ) async -> Result<Value, CheckinRefusal> {
        let client = network.generatedScopedClient(
            serverURL: serverURL, scope: scope, authorization: authorization,
            transport: transport, middlewares: [CheckinProblemMiddleware(), ExplicitNullMiddleware()]
        )
        var last = CheckinRefusal(APIProblem(.unreachable))
        for attempt in 1 ... 2 {
            do {
                return try await .success(operation(client))
            } catch {
                last = CheckinWire.refusal(error)
            }
            guard attempt == 1, last.problem.kind == .signedOut, await authorization.prepareRead(for: scope)
            else { break }
        }
        return .failure(last)
    }
}

/// Like `ProblemMiddleware`, but keeps the reason code, which decides what the person can do next.
private struct CheckinProblemMiddleware: ClientMiddleware {
    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await next(request, body, baseURL)
        guard response.status.code >= 300 else { return (response, content) }
        var envelope: Components.Schemas.ErrorEnvelope?
        if let content, let data = try? await Data(collecting: content, upTo: 64 * 1024) {
            envelope = try? JSONDecoder().decode(Components.Schemas.ErrorEnvelope.self, from: data)
        }
        throw CheckinRefusal(
            APIProblem(status: response.status.code, envelope: envelope),
            code: envelope?.error.code,
            feedbackCodes: envelope?.error.feedbackCodes ?? [],
            isFeatureUnavailable: response.status.code == 501 && envelope?.ok == false
                && envelope?.error.code == "not_available"
        )
    }
}

enum CheckinWire {
    static func text(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static func outcome(attempt: String, status: String, reason: String?, shiftDate: String?) throws -> CheckinOutcome {
        guard let status = CheckinOutcome.Status(rawValue: status) else { throw APIProblem(.unreachable) }
        return CheckinOutcome(attemptID: attempt, status: status, reason: reason, shiftDate: shiftDate)
    }

    static func refusal(_ error: any Error) -> CheckinRefusal {
        let underlying = (error as? ClientError)?.underlyingError ?? error
        return underlying as? CheckinRefusal ?? CheckinRefusal(APIProblem(underlying))
    }
}
