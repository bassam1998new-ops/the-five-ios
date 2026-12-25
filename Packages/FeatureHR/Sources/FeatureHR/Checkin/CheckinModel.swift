import CoreAuth
import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// One check-in or check-out, from the tap to the server's answer.
///
/// An attempt keeps one key and one body until the server settles it. When an answer is lost the
/// attempt is read first, and only what the server says is still undone is sent again.
@MainActor
@Observable
final class CheckinModel {
    enum Busy: Equatable {
        case locating, readingCode, starting, confirming, saving, checking
    }

    enum Unsettled: Equatable {
        /// No answer came, so it may or may not be saved.
        case noAnswer
        /// The server is still working on it.
        case processing
    }

    enum Stage: Equatable {
        case ready
        case busy(Busy)
        case scanning(PunchKind)
        case faceCheck(FaceSession)
        /// Attendance that counts.
        case done(CheckinOutcome)
        case waitingHR(CheckinOutcome)
        case stopped(CheckinNotice)
        case unsettled(Unsettled)
    }

    private struct Attempt {
        let key: UUID
        let draft: CheckinDraft
        var id: String?
        var faceFinished = false
        var confirmed = false
    }

    let context: HRFeatureContext
    let device: CheckinDevice
    private(set) var stage = Stage.ready
    private(set) var place: CheckinPlace?
    private(set) var isLocating = false
    /// The action of the latest attempt, for the words on the screen.
    private(set) var kind = PunchKind.checkIn
    /// Today's record, only to suggest the next action. The server decides what is allowed.
    private(set) var suggested = PunchKind.checkIn
    @ObservationIgnored private var attempt: Attempt?
    @ObservationIgnored private let now: @Sendable () -> Date

    init(context: HRFeatureContext, device: CheckinDevice, now: @escaping @Sendable () -> Date = { Date() }) {
        self.context = context
        self.device = device
        self.now = now
    }

    /// A new action may begin only when no attempt is waiting to be settled.
    var canBegin: Bool {
        switch stage {
        case .ready, .done, .waitingHR, .stopped: !isLocating
        default: false
        }
    }

    func load() async {
        let today = WorkplaceTime.day(of: now())
        if case let .success(detail) = await context.api.myAttendanceDay(context.scope, day: today) {
            suggested = detail.day.checkInAt != nil && detail.day.checkOutAt == nil ? .checkOut : .checkIn
        }
    }

    /// Shows where the person is, without starting anything.
    func checkLocation() async {
        guard canBegin else { return }
        stage = .ready
        isLocating = true
        defer { isLocating = false }
        _ = await locate()
    }

    func begin(_ kind: PunchKind) async {
        guard canBegin else { return }
        self.kind = kind
        stage = .busy(.locating)
        guard let fix = await locate() else { return }
        switch place?.state {
        case .outside: stage = .stopped(.reason("outside_pin"))
        case .stale: stage = .stopped(.reason("gps_stale"))
        case .unavailable: stage = .stopped(.reason("gps_inaccurate"))
        // An uncertain place may still be accepted, after HR looks at it.
        default:
            // Asked here so that a refused camera does not spend one of the day's attempts.
            guard await device.face.cameraAllowed() else {
                stage = .stopped(.cameraDenied)
                return
            }
            await start(kind, proof: .location(fix))
        }
    }

    func scanCode(for kind: PunchKind) {
        guard canBegin else { return }
        self.kind = kind
        stage = .scanning(kind)
    }

    func scanEnded(_ end: CodeScanEnd) async {
        guard case let .scanning(kind) = stage else { return }
        switch end {
        case .cancelled: stage = .ready
        case .cameraDenied: stage = .stopped(.cameraDenied)
        case .unavailable: stage = .stopped(.scannerUnavailable)
        case let .read(text):
            guard let code = Self.officeCode(in: text) else {
                stage = .stopped(.notACode)
                return
            }
            stage = .busy(.readingCode)
            switch await context.api.redeemOfficeCode(context.scope, code: code, kind: kind) {
            case let .success(redemption): await start(kind, proof: .officeCode(redemption: redemption))
            case let .failure(refusal): stop(refusal)
            }
        }
    }

    func faceEnded(_ end: FaceCheckEnd) async {
        guard case .faceCheck = stage else { return }
        switch end {
        case .finished:
            attempt?.faceFinished = true
            await confirm()
        // Nothing was recorded; the unfinished attempt runs out on the server.
        case .cancelled: drop(.cancelled)
        case .cameraDenied: drop(.cameraDenied)
        case .failed: drop(.faceFailed)
        }
    }

    /// Asks the server what happened to an unsettled attempt, and finishes what is left of it.
    func checkAgain() async {
        guard case .unsettled = stage, let current = attempt else { return }
        stage = .busy(.checking)
        // Without an id the first answer never came. The same key and body name the same attempt.
        guard let id = current.id else {
            await send(current, again: true)
            return
        }
        switch await context.api.readCheckin(context.scope, attempt: id) {
        case let .success(outcome) where outcome.status == .open:
            if current.confirmed {
                await commit()
            } else if current.faceFinished {
                await confirm()
            } else {
                await send(current, again: true)
            }
        case let .success(outcome): settle(outcome)
        case let .failure(refusal): stop(refusal)
        }
    }

    func dismiss() {
        guard canBegin else { return }
        stage = .ready
    }

    /// The text of an office code, whether the QR holds it bare or at the end of a link.
    static func officeCode(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = [trimmed] + trimmed.split(whereSeparator: { "/?=&#".contains($0) }).map(String.init).reversed()
        return candidates.first { $0.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil }
    }

    private func locate() async -> DeviceFix? {
        switch await device.location.current() {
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
            switch await context.api.previewCheckinLocation(context.scope, fix: fix) {
            case let .success(place):
                self.place = place
                return fix
            case let .failure(refusal):
                place = nil
                stop(refusal)
                return nil
            }
        }
    }

    private func start(_ kind: PunchKind, proof: CheckinProof) async {
        let fresh = Attempt(key: UUID(), draft: CheckinDraft(kind: kind, reportedAt: now(), proof: proof))
        attempt = fresh
        stage = .busy(.starting)
        await send(fresh, again: false)
    }

    private func send(_ current: Attempt, again: Bool) async {
        switch await context.api.startCheckin(context.scope, key: current.key, current.draft) {
        case let .success(.faceCheck(id, session)):
            attempt?.id = id
            stage = .faceCheck(session)
        case let .success(.processing(id)):
            attempt?.id = id
            stage = .unsettled(.processing)
        case let .failure(refusal):
            stop(refusal, sentBefore: again)
        }
    }

    private func confirm() async {
        guard let id = attempt?.id else { return }
        stage = .busy(.confirming)
        switch await context.api.confirmCheckin(context.scope, attempt: id) {
        case .success:
            attempt?.confirmed = true
            await commit()
        case let .failure(refusal):
            await recover(refusal)
        }
    }

    private func commit() async {
        guard let id = attempt?.id else { return }
        stage = .busy(.saving)
        switch await context.api.commitCheckin(context.scope, attempt: id) {
        case let .success(outcome): settle(outcome)
        case let .failure(refusal): await recover(refusal)
        }
    }

    /// After a lost answer the attempt is read once. Nothing is sent from here.
    private func recover(_ refusal: CheckinRefusal) async {
        guard Self.isLost(refusal), let id = attempt?.id else {
            stop(refusal)
            return
        }
        stage = .busy(.checking)
        switch await context.api.readCheckin(context.scope, attempt: id) {
        case let .success(outcome) where outcome.status == .open: stage = .unsettled(.noAnswer)
        case let .success(outcome): settle(outcome)
        case .failure: stage = .unsettled(.noAnswer)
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
        case .open, .processing:
            stage = .unsettled(.processing)
        default:
            drop(.reason(outcome.reason ?? (outcome.status == .expired ? "expired" : nil)))
        }
    }

    /// A refusal ends the attempt. A lost answer keeps it, so it can be read.
    private func stop(_ refusal: CheckinRefusal, sentBefore: Bool = false) {
        report(refusal.problem)
        // These were turned away before the server looked, so they say nothing about an earlier send.
        let unheard = [.tooMany, .signedOut, .denied, .updateRequired].contains(refusal.problem.kind)
        if let attempt, Self.isLost(refusal) || (unheard && (sentBefore || attempt.id != nil)) {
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
