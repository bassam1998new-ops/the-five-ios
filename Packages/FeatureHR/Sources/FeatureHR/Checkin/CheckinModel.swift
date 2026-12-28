import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// One check-in or check-out, from the tap to the server's answer.
/// Healthy retries keep their exact key/body. Retirement preserves an unresolved attempt only for
/// explicit status observation after admission returns; it never continues a device or write step.
@MainActor
@Observable
final class CheckinModel {
    typealias Busy = CheckinBusy
    typealias Unsettled = CheckinUnsettled
    typealias Stage = CheckinStage
    typealias Attempt = CheckinAttempt

    let context: HRFeatureContext
    let device: CheckinDevice
    let flow: CheckinFlowStore
    @ObservationIgnored private let now: @Sendable () -> Date
    /// A temporary provider pass belongs to the initiating view only, never the root attempt store.
    @ObservationIgnored private var localFace: FaceSession?
    @ObservationIgnored private var localFaceEpoch: UUID?
    @ObservationIgnored private var localDraft: CheckinDraft?
    @ObservationIgnored private var localDraftKey: UUID?
    @ObservationIgnored private var localCamera: UUID?

    init(
        context: HRFeatureContext, device: CheckinDevice, flow: CheckinFlowStore? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.context = context
        self.device = device
        self.flow = flow ?? CheckinFlowStore(
            scope: context.scope, authorityRevision: 0, employeeID: context.employeeID,
            enabled: context.space == .employee && context.has(.checkin) && context.can(.employee(.checkIn)),
            current: { true }
        )
        self.now = now
    }

    private var attempt: Attempt? {
        get { flow.attempt }
        set { flow.attempt = newValue }
    }

    var isAvailable: Bool {
        context.isCurrent() && flow.isAvailable
    }

    var faceSession: FaceSession? {
        guard case .faceCheck = stage, isAvailable, localFaceEpoch == flow.epoch,
              cameraPresentation != nil else { return nil }
        return localFace
    }

    var hasRetriableDraft: Bool {
        localDraft != nil && localDraftKey == attempt?.key
    }

    /// A new screen cannot adopt a prior page's camera callback, even in the same scope and epoch.
    var cameraPresentation: UUID? {
        localCamera == flow.cameraPresentation ? localCamera : nil
    }

    private func clearLocalProof() {
        localDraft = nil
        localDraftKey = nil
        localFace = nil
        localFaceEpoch = nil
        localCamera = nil
    }

    /// A retained same-scope attempt is not a lease for the page that originally opened it.
    private func permits(_ epoch: UUID) -> Bool {
        context.isCurrent() && flow.permits(epoch)
    }

    private func access(_ epoch: UUID) -> CheckinScopedAccess {
        context.api.checkinAccess(context.scope) { [weak self] in self?.permits(epoch) == true }
    }

    func load() async {
        guard context.isCurrent() else { return }
        // A replaced page has only identity, not the old proof or face pass.
        if let attempt, !attempt.recoveryOnly, !hasRetriableDraft {
            flow.interrupt()
        } else if case .faceCheck = stage, faceSession == nil {
            flow.interrupt()
        } else if case .scanning = stage, cameraPresentation == nil {
            flow.interrupt()
        }
        let epoch = flow.epoch
        guard permits(epoch) else { return }
        let today = WorkplaceTime.day(of: now())
        if case let .success(detail) = await access(epoch).day(today), permits(epoch) {
            flow.suggested = detail.day.checkInAt != nil && detail.day.checkOutAt == nil ? .checkOut : .checkIn
        }
    }

    /// Shows where the person is, without starting anything.
    func checkLocation() async {
        let epoch = flow.epoch
        guard canBegin, permits(epoch) else { return }
        flow.stage = .ready
        flow.isLocating = true
        defer {
            if context.isCurrent(), flow.epoch == epoch {
                flow.isLocating = false
            }
        }
        _ = await locate(epoch)
    }

    func begin(_ kind: PunchKind) async {
        let epoch = flow.epoch
        guard canBegin, permits(epoch) else { return }
        flow.kind = kind
        flow.stage = .busy(.locating)
        guard let fix = await locate(epoch), permits(epoch) else { return }
        switch place?.state {
        case .outside: flow.stage = .stopped(.reason("outside_pin"))
        case .stale: flow.stage = .stopped(.reason("gps_stale"))
        case .unavailable: flow.stage = .stopped(.reason("gps_inaccurate"))
        default:
            let cameraAllowed = await device.face.cameraAllowed()
            guard permits(epoch) else { return }
            guard cameraAllowed else { flow.stage = .stopped(.cameraDenied); return }
            await start(kind, proof: .location(fix), epoch: epoch)
        }
    }

    func scanCode(for kind: PunchKind) {
        guard canBegin, permits(flow.epoch) else { return }
        flow.holdLocalProof { [weak self] in self?.clearLocalProof() }
        localCamera = flow.presentCamera()
        flow.kind = kind
        flow.stage = .scanning(kind)
    }

    func scanEnded(_ end: CodeScanEnd, presentation: UUID?, epoch expected: UUID? = nil) async {
        let epoch = expected ?? flow.epoch
        guard case let .scanning(kind) = stage, let presentation, cameraPresentation == presentation,
              permits(epoch) else { return }
        flow.releaseLocalProof()
        switch end {
        case .cancelled: flow.stage = .ready
        case .cameraDenied: flow.stage = .stopped(.cameraDenied)
        case .unavailable: flow.stage = .stopped(.scannerUnavailable)
        case let .read(text):
            guard let code = Self.officeCode(in: text) else { flow.stage = .stopped(.notACode); return }
            flow.stage = .busy(.readingCode)
            let reply = await access(epoch).redeem(code, kind: kind)
            guard permits(epoch) else { return }
            switch reply {
            case let .success(redemption): await start(kind, proof: .officeCode(redemption: redemption), epoch: epoch)
            case let .failure(refusal): stop(refusal, epoch: epoch)
            }
        }
    }

    func faceEnded(_ end: FaceCheckEnd, presentation: UUID?, epoch expected: UUID? = nil) async {
        let epoch = expected ?? flow.epoch
        guard case .faceCheck = stage, let presentation, cameraPresentation == presentation,
              permits(epoch), attempt?.recoveryOnly == false, faceSession != nil else { return }
        flow.endCamera()
        localCamera = nil
        localFace = nil
        localFaceEpoch = nil
        switch end {
        case .finished:
            attempt?.faceFinished = true
            await confirm(epoch)
        case .cancelled: drop(.cancelled)
        case .cameraDenied: drop(.cameraDenied)
        case .failed: drop(.faceFailed)
        }
    }

    /// After retirement the explicit check can only ask about an already known server ID.
    /// No lookup by retry key is published; an unidentified attempt remains unresolved.
    func checkAgain() async {
        let epoch = flow.epoch
        guard canCheckAgain, permits(epoch), let current = attempt else { return }
        flow.stage = .busy(.checking)
        guard let id = current.id else {
            await send(current, again: true, epoch: epoch)
            return
        }
        let reply = await access(epoch).status(id)
        guard permits(epoch), attempt?.key == current.key else { return }
        switch reply {
        case let .success(outcome):
            guard sameID(outcome.attemptID, id) else { flow.stage = .unsettled(.noAnswer); return }
            if outcome.status == .open, !current.recoveryOnly {
                if current.confirmed {
                    await commit(epoch)
                } else if current.faceFinished {
                    await confirm(epoch)
                } else {
                    await send(current, again: true, epoch: epoch)
                }
            } else {
                settle(outcome)
            }
        case let .failure(refusal): stop(refusal, epoch: epoch)
        }
    }

    func dismiss() {
        guard canBegin else { return }
        flow.stage = .ready
    }
}

private extension CheckinModel {
    private func locate(_ epoch: UUID) async -> DeviceFix? {
        guard permits(epoch) else { return nil }
        let result = await device.location.current()
        guard permits(epoch) else { return nil }
        switch result {
        case let .failure(failure):
            flow.place = nil
            let notice: CheckinNotice = switch failure {
            case .denied: .locationDenied
            case .approximateOnly: .locationApproximate
            case .unavailable: .locationUnavailable
            }
            flow.stage = .stopped(notice)
            return nil
        case let .success(fix):
            let answer = await access(epoch).location(fix)
            guard permits(epoch) else { return nil }
            switch answer {
            case let .success(place):
                flow.place = place
                return fix
            case let .failure(refusal):
                flow.place = nil
                stop(refusal, epoch: epoch)
                return nil
            }
        }
    }

    private func start(_ kind: PunchKind, proof: CheckinProof, epoch: UUID) async {
        guard permits(epoch), attempt == nil else { return }
        let fresh = Attempt(key: UUID(), kind: kind)
        flow.holdLocalProof { [weak self] in self?.clearLocalProof() }
        localDraft = CheckinDraft(kind: kind, reportedAt: now(), proof: proof)
        localDraftKey = fresh.key
        attempt = fresh
        flow.stage = .busy(.starting)
        await send(fresh, again: false, epoch: epoch)
    }

    private func sameID(_ first: String, _ second: String) -> Bool {
        guard let firstID = UUID(uuidString: first), let secondID = UUID(uuidString: second) else { return false }
        return firstID == secondID
    }

    /// Even a response finishing after the feature was retired may identify the *original* attempt.
    /// Do not retain its face session or continue a step under the retired epoch.
    private func rememberID(_ id: String, key: UUID) -> Bool {
        guard !flow.isRetired, let current = attempt, current.key == key,
              UUID(uuidString: id) != nil, current.id.map({ sameID($0, id) }) ?? true
        else { return false }
        attempt?.id = id
        return true
    }

    private func send(_ current: Attempt, again: Bool, epoch: UUID) async {
        guard permits(epoch), !current.recoveryOnly, attempt?.key == current.key,
              localDraftKey == current.key, let draft = localDraft else { return }
        switch await access(epoch).start(key: current.key, draft) {
        case let .success(.faceCheck(id, session)):
            guard rememberID(id, key: current.key) else {
                if permits(epoch) {
                    flow.stage = .unsettled(.noAnswer)
                }
                return
            }
            guard permits(epoch) else { return }
            localFace = session
            localFaceEpoch = epoch
            localCamera = flow.presentCamera()
            flow.stage = .faceCheck
        case let .success(.processing(id)):
            guard rememberID(id, key: current.key) else {
                if permits(epoch) {
                    flow.stage = .unsettled(.noAnswer)
                }
                return
            }
            guard permits(epoch) else { return }
            flow.stage = .unsettled(.processing)
        case let .failure(refusal):
            guard permits(epoch), attempt?.key == current.key else { return }
            stop(refusal, epoch: epoch, sentBefore: again, discardFirst: !again && current.id == nil)
        }
    }

    private func confirm(_ epoch: UUID) async {
        guard let current = attempt, let id = current.id, !current.recoveryOnly, permits(epoch) else { return }
        flow.stage = .busy(.confirming)
        let reply = await access(epoch).confirm(id)
        guard permits(epoch), attempt?.key == current.key else { return }
        switch reply {
        case .success:
            attempt?.confirmed = true
            await commit(epoch)
        case let .failure(refusal): await recover(refusal, epoch: epoch)
        }
    }

    private func commit(_ epoch: UUID) async {
        guard let current = attempt, let id = current.id, !current.recoveryOnly, permits(epoch) else { return }
        flow.stage = .busy(.saving)
        let reply = await access(epoch).commit(id)
        guard !flow.isRetired, attempt?.key == current.key else { return }
        switch reply {
        case let .success(outcome):
            guard sameID(outcome.attemptID, id) else { flow.stage = .unsettled(.noAnswer); return }
            // A verified original receipt may settle the exact action, even if its feature just closed.
            settle(outcome)
        case let .failure(refusal):
            guard permits(epoch) else { return }
            await recover(refusal, epoch: epoch)
        }
    }

    /// A healthy lost answer is read once. Feature retirement always stops automatic recovery.
    private func recover(_ refusal: CheckinRefusal, epoch: UUID) async {
        guard permits(epoch) else { return }
        guard Self.isLost(refusal), let current = attempt, let id = current.id, !current.recoveryOnly else {
            stop(refusal, epoch: epoch)
            return
        }
        flow.stage = .busy(.checking)
        let reply = await access(epoch).status(id)
        guard permits(epoch), attempt?.key == current.key else { return }
        switch reply {
        case let .success(outcome) where sameID(outcome.attemptID, id) && outcome.status != .open: settle(outcome)
        case let .failure(problem) where problem.isFeatureUnavailable: stop(problem, epoch: epoch)
        default: flow.stage = .unsettled(.noAnswer)
        }
    }

    private func settle(_ outcome: CheckinOutcome) {
        if outcome.countsAsAttendance {
            flow.releaseLocalProof()
            attempt = nil
            flow.suggested = kind == .checkIn ? .checkOut : .checkIn
            flow.stage = .done(outcome)
            return
        }
        switch outcome.status {
        case .waitingHR:
            flow.releaseLocalProof()
            attempt = nil
            flow.stage = .waitingHR(outcome)
        case .open, .processing: flow.stage = .unsettled(.processing)
        default: drop(.reason(outcome.reason ?? (outcome.status == .expired ? "expired" : nil)))
        }
    }

    private func stop(_ refusal: CheckinRefusal, epoch: UUID, sentBefore: Bool = false, discardFirst: Bool = false) {
        if refusal.isFeatureUnavailable {
            flow.refuseFeature(epoch, discardFirst: discardFirst)
            return
        }
        report(refusal.problem)
        let unheard = [.tooMany, .signedOut, .denied, .updateRequired, .notAvailable].contains(refusal.problem.kind)
        if let attempt, attempt.recoveryOnly || Self.isLost(refusal) || (unheard && (sentBefore || attempt.id != nil)) {
            flow.stage = .unsettled(.noAnswer)
            return
        }
        drop(.refusal(refusal))
    }

    private func drop(_ notice: CheckinNotice) {
        flow.releaseLocalProof()
        attempt = nil
        flow.stage = .stopped(notice)
    }

    private static func isLost(_ refusal: CheckinRefusal) -> Bool {
        refusal.problem.leavesWriteUnconfirmed
    }

    private func report(_ problem: APIProblem) {
        if [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            context.report(problem)
        }
    }
}
