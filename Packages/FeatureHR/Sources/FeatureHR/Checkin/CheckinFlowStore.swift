import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

enum CheckinBusy: Equatable {
    case locating, readingCode, starting, confirming, saving, checking
}

enum CheckinUnsettled: Equatable {
    case noAnswer
    case processing
}

enum CheckinStage: Equatable {
    case ready
    case busy(CheckinBusy)
    case scanning(PunchKind)
    case faceCheck(FaceSession)
    case done(CheckinOutcome)
    case waitingHR(CheckinOutcome)
    case stopped(CheckinNotice)
    case unsettled(CheckinUnsettled)
}

struct CheckinAttempt {
    let key: UUID
    let draft: CheckinDraft
    var id: String?
    var faceFinished = false
    var confirmed = false
    var recoveryOnly = false
}

/// One in-memory check-in journey for a verified employee scope. It outlives the page being hidden
/// by a feature change, never the account, permission revision or employee identity.
@MainActor
@Observable
public final class CheckinFlowStore {
    public let id = UUID()
    private let scope: SessionScope
    private let revision: Int
    private let employeeID: UUID?
    private(set) var epoch = UUID()
    public private(set) var isRetired = false
    private var published: Bool
    private var contradicted = false
    @ObservationIgnored private let current: @MainActor @Sendable () -> Bool
    @ObservationIgnored private let featureRefused: @MainActor () -> Void

    var stage = CheckinStage.ready
    var place: CheckinPlace?
    var isLocating = false
    var kind = PunchKind.checkIn
    var suggested = PunchKind.checkIn
    var attempt: CheckinAttempt?

    public init(
        scope: SessionScope, authorityRevision: Int, employeeID: UUID?, enabled: Bool,
        current: @escaping @MainActor @Sendable () -> Bool, featureRefused: @escaping @MainActor () -> Void = {}
    ) {
        self.scope = scope
        revision = authorityRevision
        self.employeeID = employeeID
        published = enabled && employeeID != nil
        self.current = current
        self.featureRefused = featureRefused
    }

    public func matches(scope: SessionScope, authorityRevision: Int, employeeID: UUID?) -> Bool {
        !isRetired && self.scope == scope && revision == authorityRevision && self.employeeID == employeeID
    }

    public var isAvailable: Bool {
        !isRetired && published && !contradicted && current()
    }

    public var hasUnresolvedAttempt: Bool {
        attempt != nil
    }

    /// A current false answer settles the contradiction in the direction of refusal. A repeated
    /// true flag after a route-level 501 does not undo it; only a later false-to-true transition does.
    public func publish(enabled: Bool) {
        guard !isRetired else { return }
        if !enabled {
            guard published || contradicted else { return }
            published = false
            contradicted = false
            interrupt()
        } else {
            if !published {
                published = true
            }
            resumePresentation()
        }
    }

    public func resumePresentation() {
        if attempt == nil, isAvailable, stage == .stopped(.reason("not_available")) {
            stage = .ready
        }
    }

    func permits(_ token: UUID) -> Bool {
        guard !isRetired, epoch == token else { return false }
        guard isAvailable else {
            interrupt()
            return false
        }
        return true
    }

    /// The exact 501 not_available door rejected an admitted operation. In particular a stale
    /// availability answer cannot cause another attempt or a device prompt.
    func refuseFeature(_ token: UUID, discardFirst: Bool = false) {
        guard !isRetired, epoch == token, !contradicted else { return }
        if discardFirst {
            attempt = nil
        }
        contradicted = true
        interrupt()
        featureRefused()
    }

    public func interrupt() {
        epoch = UUID()
        place = nil
        isLocating = false
        if attempt != nil {
            attempt?.recoveryOnly = true
            stage = .unsettled(.noAnswer)
        } else {
            stage = .stopped(.reason("not_available"))
        }
    }

    public func retire() {
        isRetired = true
        attempt = nil
        interrupt()
    }
}
