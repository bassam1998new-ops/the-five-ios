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

    private(set) var stage: Stage {
        get { flow.stage }
        set { flow.stage = newValue }
    }

    private(set) var place: CheckinPlace? {
        get { flow.place }
        set { flow.place = newValue }
    }

    private(set) var isLocating: Bool {
        get { flow.isLocating }
        set { flow.isLocating = newValue }
    }

    private(set) var kind: PunchKind {
        get { flow.kind }
        set { flow.kind = newValue }
    }

    private(set) var suggested: PunchKind {
        get { flow.suggested }
        set { flow.suggested = newValue }
    }

    private var attempt: Attempt? {
        get { flow.attempt }
        set { flow.attempt = newValue }
    }

    var isAvailable: Bool {
        flow.isAvailable
    }

    var canBegin: Bool {
        guard isAvailable, attempt == nil else { return false }
        return switch stage {
        case .ready, .done, .waitingHR, .stopped: !isLocating
        default: false
        }
    }

    var canCheckAgain: Bool {
        guard isAvailable, case .unsettled = stage, let attempt else { return false }
        return !attempt.recoveryOnly || attempt.id != nil
    }

    var unidentifiedRecovery: Bool {
        attempt?.recoveryOnly == true && attempt?.id == nil
    }

    private func access(_ epoch: UUID) -> CheckinScopedAccess {
        context.api.checkinAccess(context.scope) { [weak flow] in flow?.permits(epoch) == true }
    }

    func load() async {
        let epoch = flow.epoch
        guard flow.permits(epoch) else { return }
        let today = WorkplaceTime.day(of: now())
        if case let .success(detail) = await access(epoch).day(today), flow.permits(epoch) {
            suggested = detail.day.checkInAt != nil && detail.day.checkOutAt == nil ? .checkOut : .checkIn
        }
    }

    /// Shows where the person is, without starting anything.
    func checkLocation() async {
        let epoch = flow.epoch
        guard canBegin, flow.permits(epoch) else { return }
        stage = .ready
        isLocating = true
        defer {
            if flow.epoch == epoch {
                isLocating = false
            }
        }
        _ = await locate(epoch)
    }

    func begin(_ kind: PunchKind) async {
        let epoch = flow.epoch
        guard canBegin, flow.permits(epoch) else { return }
        self.kind = kind
        stage = .busy(.locating)
        guard let fix = await locate(epoch), flow.permits(epoch) else { return }
        switch place?.state {
        case .outside: stage = .stopped(.reason("outside_pin"))
        case .stale: stage = .stopped(.reason("gps_stale"))
        case .unavailable: stage = .stopped(.reason("gps_inaccurate"))
        default:
            let cameraAllowed = await device.face.cameraAllowed()
            guard flow.permits(epoch) else { return }
            guard cameraAllowed else { stage = .stopped(.cameraDenied); return }
            await start(kind, proof: .location(fix), epoch: epoch)
        }
    }

    func scanCode(for kind: PunchKind) {
        guard canBegin, flow.permits(flow.epoch) else { return }
        self.kind = kind
        stage = .scanning(kind)
    }

    func scanEnded(_ end: CodeScanEnd, epoch expected: UUID? = nil) async {
        let epoch = expected ?? flow.epoch
        guard case let .scanning(kind) = stage, flow.permits(epoch) else { return }
        switch end {
        case .cancelled: stage = .ready
        case .cameraDenied: stage = .stopped(.cameraDenied)
        case .unavailable: stage = .stopped(.scannerUnavailable)
        case let .read(text):
            guard let code = Self.officeCode(in: text) else { stage = .stopped(.notACode); return }
            stage = .busy(.readingCode)
            let reply = await access(epoch).redeem(code, kind: kind)
            guard flow.permits(epoch) else { return }
            switch reply {
            case let .success(redemption): await start(kind, proof: .officeCode(redemption: redemption), epoch: epoch)
            case let .failure(refusal): stop(refusal, epoch: epoch)
            }
        }
    }

    func faceEnded(_ end: FaceCheckEnd, epoch expected: UUID? = nil) async {
        let epoch = expected ?? flow.epoch
        guard case .faceCheck = stage, flow.permits(epoch), attempt?.recoveryOnly == false else { return }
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
        guard canCheckAgain, flow.permits(epoch), let current = attempt else { return }
        stage = .busy(.checking)
        guard let id = current.id else {
            await send(current, again: true, epoch: epoch)
            return
        }
        let reply = await access(epoch).status(id)
        guard flow.permits(epoch), attempt?.key == current.key else { return }
        switch reply {
        case let .success(outcome):
            guard sameID(outcome.attemptID, id) else { stage = .unsettled(.noAnswer); return }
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
        stage = .ready
    }

    static func officeCode(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = [trimmed] + trimmed.split(whereSeparator: { "/?=&#".contains($0) }).map(String.init).reversed()
        return candidates.first { $0.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil }
    }
}

private extension CheckinModel {
    private func locate(_ epoch: UUID) async -> DeviceFix? {
        guard flow.permits(epoch) else { return nil }
        let result = await device.location.current()
        guard flow.permits(epoch) else { return nil }
        switch result {
        case let .failure(failure):
            place = nil
            let notice: CheckinNotice = switch failure {
            case .denied: .locationDenied
            case .approximateOnly: .locationApproximate
            case .unavailable: .locationUnavailable
            }
            stage = .stopped(notice)
            return nil
        case let .success(fix):
            let answer = await access(epoch).location(fix)
            guard flow.permits(epoch) else { return nil }
            switch answer {
            case let .success(place):
                self.place = place
                return fix
            case let .failure(refusal):
                place = nil
                stop(refusal, epoch: epoch)
                return nil
            }
        }
    }

    private func start(_ kind: PunchKind, proof: CheckinProof, epoch: UUID) async {
        guard flow.permits(epoch), attempt == nil else { return }
        let fresh = Attempt(key: UUID(), draft: CheckinDraft(kind: kind, reportedAt: now(), proof: proof))
        attempt = fresh
        stage = .busy(.starting)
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
        guard flow.permits(epoch), !current.recoveryOnly, attempt?.key == current.key else { return }
        switch await access(epoch).start(key: current.key, current.draft) {
        case let .success(.faceCheck(id, session)):
            guard rememberID(id, key: current.key) else {
                if flow.permits(epoch) {
                    stage = .unsettled(.noAnswer)
                }
                return
            }
            guard flow.permits(epoch) else { return }
            stage = .faceCheck(session)
        case let .success(.processing(id)):
            guard rememberID(id, key: current.key) else {
                if flow.permits(epoch) {
                    stage = .unsettled(.noAnswer)
                }
                return
            }
            guard flow.permits(epoch) else { return }
            stage = .unsettled(.processing)
        case let .failure(refusal):
            guard flow.permits(epoch), attempt?.key == current.key else { return }
            stop(refusal, epoch: epoch, sentBefore: again, discardFirst: !again && current.id == nil)
        }
    }

    private func confirm(_ epoch: UUID) async {
        guard let current = attempt, let id = current.id, !current.recoveryOnly, flow.permits(epoch) else { return }
        stage = .busy(.confirming)
        let reply = await access(epoch).confirm(id)
        guard flow.permits(epoch), attempt?.key == current.key else { return }
        switch reply {
        case .success:
            attempt?.confirmed = true
            await commit(epoch)
        case let .failure(refusal): await recover(refusal, epoch: epoch)
        }
    }

    private func commit(_ epoch: UUID) async {
        guard let current = attempt, let id = current.id, !current.recoveryOnly, flow.permits(epoch) else { return }
        stage = .busy(.saving)
        let reply = await access(epoch).commit(id)
        guard !flow.isRetired, attempt?.key == current.key else { return }
        switch reply {
        case let .success(outcome):
            guard sameID(outcome.attemptID, id) else { stage = .unsettled(.noAnswer); return }
            // A verified original receipt may settle the exact action, even if its feature just closed.
            settle(outcome)
        case let .failure(refusal):
            guard flow.permits(epoch) else { return }
            await recover(refusal, epoch: epoch)
        }
    }

    /// A healthy lost answer is read once. Feature retirement always stops automatic recovery.
    private func recover(_ refusal: CheckinRefusal, epoch: UUID) async {
        guard flow.permits(epoch) else { return }
        guard Self.isLost(refusal), let current = attempt, let id = current.id, !current.recoveryOnly else {
            stop(refusal, epoch: epoch)
            return
        }
        stage = .busy(.checking)
        let reply = await access(epoch).status(id)
        guard flow.permits(epoch), attempt?.key == current.key else { return }
        switch reply {
        case let .success(outcome) where sameID(outcome.attemptID, id) && outcome.status != .open: settle(outcome)
        case let .failure(problem) where problem.isFeatureUnavailable: stop(problem, epoch: epoch)
        default: stage = .unsettled(.noAnswer)
        }
    }

    private func settle(_ outcome: CheckinOutcome) {
        if outcome.countsAsAttendance {
            attempt = nil
            suggested = kind == .checkIn ? .checkOut : .checkIn
            stage = .done(outcome)
            return
        }
        switch outcome.status {
        case .waitingHR:
            attempt = nil
            stage = .waitingHR(outcome)
        case .open, .processing: stage = .unsettled(.processing)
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
            stage = .unsettled(.noAnswer)
            return
        }
        drop(.refusal(refusal))
    }

    private func drop(_ notice: CheckinNotice) {
        attempt = nil
        stage = .stopped(notice)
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
