import CoreNetwork

/// Why an attempt stopped, and what the person can do about it.
struct CheckinNotice: Equatable {
    enum NextStep: Equatable {
        /// Start a new attempt.
        case tryAgain
        case openSettings
        /// Nothing to repeat here; HR or the attendance page settles it.
        case askHR
        case none
    }

    /// A key in the Checkin strings table.
    let key: String
    let next: NextStep
    /// The server's sentence, for a reason this version has no words for.
    var serverText: String?

    static let locationDenied = Self(key: "location.denied", next: .openSettings)
    static let locationApproximate = Self(key: "location.approximate", next: .openSettings)
    static let locationUnavailable = Self(key: "location.unavailable", next: .tryAgain)
    static let cameraDenied = Self(key: "camera.denied", next: .openSettings)
    static let scannerUnavailable = Self(key: "camera.unavailable", next: .tryAgain)
    static let notACode = Self(key: "code.unreadable", next: .tryAgain)
    static let faceFailed = Self(key: "face.failed", next: .tryAgain)
    static let cancelled = Self(key: "cancelled", next: .tryAgain)

    private static let steps: [String: NextStep] = [
        "checkin_not_live": .askHR, "method_disabled": .askHR, "place_inactive": .askHR,
        "not_started": .askHR, "no_face_setup": .askHR, "offboarded": .askHR, "spot_absent": .askHR,
        "outside_pin": .tryAgain, "gps_inaccurate": .tryAgain, "gps_stale": .tryAgain,
        "not_live": .tryAgain, "face_mismatch": .tryAgain, "spot_face_mismatch": .tryAgain,
        "photo_invalid": .tryAgain, "photo_repeat": .tryAgain, "too_soon": .tryAgain,
        "provider_unavailable": .tryAgain, "invalid_input": .tryAgain, "expired": .tryAgain,
        "expired_or_unknown": .tryAgain, "already_used": .tryAgain,
        "already_in": .none, "already_out": .none, "no_checkin": .none,
        "daily_cap": .askHR, "not_available": .askHR,
    ]

    static var knownCodes: [String] {
        steps.keys.sorted()
    }

    static func reason(_ code: String?, serverText: String? = nil) -> Self {
        if let code, let next = steps[code] {
            return Self(key: "reason.\(code)", next: next)
        }
        return Self(key: "reason.unknown", next: .tryAgain, serverText: serverText)
    }

    static func refusal(_ refusal: CheckinRefusal) -> Self {
        if let code = refusal.code, steps[code] != nil {
            return reason(code)
        }
        return switch refusal.problem.kind {
        case .notAvailable: reason("not_available")
        case .tooMany: Self(key: "tooMany", next: .tryAgain)
        default: reason(refusal.code, serverText: refusal.problem.message)
        }
    }
}
