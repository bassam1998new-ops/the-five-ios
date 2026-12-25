#if DEBUG
import Foundation

/// What the sample check-in engine answers. The default is a person at work whose record is saved.
public struct PreviewCheckinScenario: Sendable {
    public struct Refusal: Sendable {
        public let status: Int
        public let code: String

        public init(_ status: Int, _ code: String) {
            self.status = status
            self.code = code
        }
    }

    /// `inside`, `uncertain`, `outside`, `stale` or `unavailable`.
    public var place = "inside"
    /// What a commit records: any attempt status.
    public var outcome = "saved"
    public var reason: String?
    /// The face service is busy, so the attempt starts without a face check.
    public var startsProcessing = false
    public var refuseCode: Refusal?
    public var refuseStart: Refusal?
    public var refuseConfirm: Refusal?
    public var refuseCommit: Refusal?

    public init() {}
}

/// Invented check-ins. One key names one attempt, as the real engine does.
enum PreviewCheckin {
    @Sendable
    static func handle(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply? {
        guard state.features.contains("checkin"), let pieces = call.pieces(after: "/v1/checkin"),
              let person = call.person
        else { return nil }
        guard person.employeeID != nil else {
            return .refusal(404, "not_found", "Your account is not linked to an employee record. Ask HR.")
        }
        switch (call.method, pieces.first, pieces.count) {
        case ("POST", "location", 1): return location(state.checkin)
        case ("POST", "office-qr", 1): return officeCode(state.checkin)
        case ("POST", "attempts", 1): return start(call, &state)
        case ("GET", "attempts", 2): return attempt(pieces[1], call, &state)
        case ("POST", "attempts", 3): return attempt(pieces[1], call, &state, step: pieces[2])
        default: return nil
        }
    }

    private static func refusal(_ value: PreviewCheckinScenario.Refusal) -> PreviewReply {
        .refusal(value.status, value.code)
    }

    private static func location(_ scenario: PreviewCheckinScenario) -> PreviewReply {
        let distance: Double = scenario.place == "outside" ? 420 : 25
        let assessment: PreviewJSON = [
            "status": .string(scenario.place), "placeId": .string(PreviewClock.id(8100)),
            "distanceM": .number(distance), "accuracyM": 12, "requiredAccuracyM": 50,
        ]
        return .success(["assessment": assessment])
    }

    private static func officeCode(_ scenario: PreviewCheckinScenario) -> PreviewReply {
        if let value = scenario.refuseCode {
            return refusal(value)
        }
        return .success([
            "redemptionId": .string(PreviewClock.id(8200)), "placeId": .string(PreviewClock.id(8100)),
            "attendanceCounted": false,
        ])
    }

    private static func start(_ call: PreviewRequest, _ state: inout PreviewState) -> PreviewReply {
        guard let key = call.key, UUID(uuidString: key) != nil else {
            return .refusal(400, "validation_error", "A valid UUID Idempotency-Key header is required.")
        }
        var rows = state.tables["checkin", default: []]
        if let row = rows.first(where: { $0["key"].text == key }) {
            guard row["body"] == call.body else {
                return .refusal(409, "idempotency_conflict", "This key was already used for another attempt.")
            }
            return started(row, state.checkin)
        }
        if let value = state.checkin.refuseStart {
            return refusal(value)
        }
        let row: PreviewJSON = [
            "id": .string(PreviewClock.id(8300 + rows.count)), "key": .string(key), "body": call.body,
            "status": .string(state.checkin.startsProcessing ? "processing" : "open"), "confirmed": false,
        ]
        rows.append(row)
        state.tables["checkin"] = rows
        return started(row, state.checkin)
    }

    private static func started(_ row: PreviewJSON, _ scenario: PreviewCheckinScenario) -> PreviewReply {
        if scenario.startsProcessing {
            return .success([
                "attemptId": row["id"], "status": "processing", "processingReason": "provider_unavailable",
            ])
        }
        let later = PreviewClock.instant(1)
        let keys: PreviewJSON = [
            "accessKeyId": "sample", "secretAccessKey": "sample", "sessionToken": "sample",
            "expiration": .string(later),
        ]
        let liveness: PreviewJSON = [
            "sessionId": "sample-session", "region": "sample-region", "expiresAt": .string(later), "credentials": keys,
        ]
        return .success(["attemptId": row["id"], "liveness": liveness])
    }

    private static func attempt(
        _ id: String, _ call: PreviewRequest, _ state: inout PreviewState, step: String? = nil
    ) -> PreviewReply {
        var rows = state.tables["checkin", default: []]
        guard let index = rows.firstIndex(where: { $0["id"].text == id }) else {
            return .refusal(404, "expired_or_unknown", "That attempt is no longer open.")
        }
        switch step {
        case nil:
            var data: PreviewJSON = ["outcome": outcome(rows[index], state.checkin)]
            data["shiftDate"] = .string(PreviewClock.day(0))
            return .success(data)
        case "confirm":
            if let value = state.checkin.refuseConfirm {
                return refusal(value)
            }
            rows[index]["confirmed"] = true
            state.tables["checkin"] = rows
            return .success(["live": true])
        case "commit":
            if let value = state.checkin.refuseCommit {
                return refusal(value)
            }
            guard rows[index]["confirmed"] == .bool(true) else {
                return .refusal(409, "not_live", "The face check is not finished.")
            }
            rows[index]["status"] = .string(state.checkin.outcome)
            state.tables["checkin"] = rows
            return .success(["outcome": outcome(rows[index], state.checkin)])
        default:
            return .refusal(404, "not_found", "Not found.")
        }
    }

    private static func outcome(_ row: PreviewJSON, _ scenario: PreviewCheckinScenario) -> PreviewJSON {
        [
            "attemptId": row["id"], "status": row["status"],
            "reason": scenario.reason.map(PreviewJSON.string) ?? .null,
        ]
    }
}
#endif
