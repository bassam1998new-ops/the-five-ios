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
    case faceCheck
    case done(CheckinOutcome)
    case waitingHR(CheckinOutcome)
    case stopped(CheckinNotice)
    case unsettled(CheckinUnsettled)
}

struct CheckinAttempt {
    let key: UUID
    let kind: PunchKind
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
    private(set) var cameraPresentation: UUID?
    public private(set) var isRetired = false
    private var published: Bool
    private var contradicted = false
    @ObservationIgnored private let current: @MainActor @Sendable () -> Bool
    @ObservationIgnored private let featureRefused: @MainActor () -> Void
    /// Weak page-local clear callback only. The root store never contains proof or provider passes.
    @ObservationIgnored private var clearLocalProof: (@MainActor () -> Void)?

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

    func holdLocalProof(_ clear: @escaping @MainActor () -> Void) {
        releaseLocalProof()
        clearLocalProof = clear
    }

    func presentCamera() -> UUID {
        let token = UUID()
        cameraPresentation = token
        return token
    }

    func endCamera() {
        cameraPresentation = nil
    }

    func releaseLocalProof() {
        endCamera()
        let clear = clearLocalProof
        clearLocalProof = nil
        clear?()
    }

    public func interrupt() {
        releaseLocalProof()
        epoch = UUID()
        place = nil
        isLocating = false
        if attempt != nil {
            attempt?.recoveryOnly = true
            attempt?.faceFinished = false
            attempt?.confirmed = false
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

/// The shared state exposes only display values, never the page-local proof.
extension CheckinModel {
    var stage: Stage {
        flow.stage
    }

    var canBegin: Bool {
        guard isAvailable, flow.attempt == nil else { return false }
        return switch stage {
        case .ready, .done, .waitingHR, .stopped: !isLocating
        default: false
        }
    }

    var canCheckAgain: Bool {
        guard isAvailable, case .unsettled = stage, let attempt = flow.attempt else { return false }
        return attempt.recoveryOnly ? attempt.id != nil : hasRetriableDraft
    }

    var unidentifiedRecovery: Bool {
        flow.attempt?.recoveryOnly == true && flow.attempt?.id == nil
    }

    var place: CheckinPlace? {
        flow.place
    }

    var isLocating: Bool {
        flow.isLocating
    }

    var kind: PunchKind {
        flow.kind
    }

    var suggested: PunchKind {
        flow.suggested
    }

    static func officeCode(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = [trimmed] + trimmed.split(whereSeparator: { "/?=&#".contains($0) }).map(String.init).reversed()
        return candidates.first { $0.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil }
    }
}
