import CoreNetwork
import Foundation
import Observation

/// A person's own corrections, the form that asks for one, and the month when the server offers it.
@MainActor
@Observable
final class MyAttendanceModel {
    static let daysBack = 60

    let context: HRFeatureContext
    let workday: OwnWorkdayModel
    private(set) var corrections = LiveLoad<[AttendanceCorrection]>()
    private(set) var month = LiveLoad<AttendanceMonth>()
    private(set) var dayDetail = LiveLoad<AttendanceDayDetail>()
    let write: SafeWrite<CorrectionRequest, CorrectionReceipt>
    private(set) var shownMonth: String
    var day: Date
    var time: Date
    var kind = PunchKind.checkIn
    var reason = ""
    private(set) var showsInvalid = false

    private let now: () -> Date
    @ObservationIgnored private let media: any ProofConverting
    @ObservationIgnored private var proofs: [UUID: CorrectionProofModel] = [:]
    private let proofSelections = ProofSelectionOwner()

    init(
        context: HRFeatureContext, now: @escaping () -> Date = Date.init, media: any ProofConverting = ProofMedia.phone
    ) {
        self.media = media
        self.context = context
        self.now = now
        workday = OwnWorkdayModel(context: context, now: now)
        let today = WorkplaceTime.day(of: now())
        shownMonth = String(today.prefix(7))
        let noon = WorkplaceTime.noon(of: today) ?? now()
        day = noon
        time = WorkplaceTime.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: noon) ?? noon
        let api = context.ownAPI(.attendance)
        write = SafeWrite { draft, key in
            await api.requestCorrection(context.scope, key: key, draft)
        }
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    var isAdmitted: Bool { context.admitsOwn(.attendance) }

    var showsMonth: Bool {
        isAdmitted && context.has(.attendance)
    }

    private func retire() {
        corrections = LiveLoad()
        month = LiveLoad()
        dayDetail = LiveLoad()
        write.retire()
        reason = ""
        proofs.values.forEach { $0.retire() }
        proofs.removeAll()
    }

    var today: String {
        WorkplaceTime.day(of: now())
    }

    var canGoForward: Bool {
        shownMonth < String(today.prefix(7))
    }

    /// From the start of the oldest allowed day to the end of today, so no future day can be picked.
    var dayRange: ClosedRange<Date> {
        let calendar = WorkplaceTime.calendar
        let start = calendar.startOfDay(for: now())
        let first = calendar.date(byAdding: .day, value: -Self.daysBack, to: start) ?? start
        let end = calendar.date(byAdding: .day, value: 1, to: start)?.addingTimeInterval(-1) ?? now()
        return first ... end
    }

    /// Nil while the form cannot be sent.
    var request: CorrectionRequest? {
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = WorkplaceTime.day(of: day)
        let first = WorkplaceTime.day(of: dayRange.lowerBound)
        guard (3 ... 1000).contains(text.count), key >= first, key <= today else { return nil }
        return CorrectionRequest(day: key, kind: kind, time: WorkplaceTime.clock(of: time), reason: text)
    }

    func proof(for correction: UUID) -> CorrectionProofModel {
        let askedAt = corrections.value?.first { $0.id == correction }?.evidence?.askedAt
        if let model = proofs[correction], model.askedAt == askedAt { return model }
        proofs[correction]?.retire()
        let model = CorrectionProofModel(
            context: context, correction: correction, askedAt: askedAt, media: media, selections: proofSelections,
            current: { [weak self] in
                guard let self, isAdmitted, corrections.problem == nil, !corrections.isLoading else { return nil }
                return corrections.value?.first { $0.id == correction }
            },
            reload: { [weak self] in
                await self?.loadCorrections()
            }
        )
        proofs[correction] = model
        return model
    }

    func load() async {
        async let schedule: Void = workday.load()
        await loadCorrections()
        if showsMonth {
            await loadMonth()
        }
        await schedule
    }

    func loadCorrections() async {
        guard isAdmitted else { return }
        // An in-flight picker must not gain admission again across a suspended record read.
        proofs.values.forEach { $0.invalidatePresentation() }
        let load = corrections
        let api = context.ownAPI(.attendance)
        let problem = await load.load { await api.myCorrections(context.scope) }
        guard isAdmitted, corrections === load, !Task.isCancelled else { return }
        if problem == nil {
            for (id, proof) in Array(proofs) where !proof.isCurrentRequest {
                proof.retire()
                proofs.removeValue(forKey: id)
            }
        }
        note(problem)
    }

    func loadMonth(fresh: Bool = false) async {
        guard showsMonth else { return }
        let wanted = shownMonth
        let load = month
        let api = context.ownAPI(.attendance, requiring: [.attendance]) { [weak self] in
            self?.shownMonth == wanted && self?.month === load
        }
        let problem = await load.load(fresh: fresh) { await api.myAttendance(context.scope, month: wanted) }
        if showsMonth, month === load, shownMonth == wanted, !Task.isCancelled { note(problem) }
    }

    func moveMonth(_ delta: Int) async {
        guard delta < 0 || canGoForward, let next = WorkplaceTime.month(shownMonth, adding: delta) else { return }
        shownMonth = next
        await loadMonth(fresh: true)
    }

    func loadDay(_ key: String) async {
        guard showsMonth, ServerDate.isDay(key) else { return }
        let load = LiveLoad<AttendanceDayDetail>()
        dayDetail = load
        let api = context.ownAPI(.attendance, requiring: [.attendance]) { [weak self] in self?.dayDetail === load }
        let problem = await load.load { await api.myAttendanceDay(context.scope, day: key) }
        if showsMonth, dayDetail === load, !Task.isCancelled { note(problem) }
    }

    func send() async {
        guard isAdmitted else { return }
        guard let request else {
            showsInvalid = true
            return
        }
        showsInvalid = false
        await write.send(request)
        guard isAdmitted, !Task.isCancelled else { return }
        if write.isSaved {
            await confirmed()
        } else {
            note(write.problem)
        }
    }

    func confirmed() async {
        await load()
    }

    /// Called when the form closes. A finished request leaves a clean form behind.
    func closeForm() {
        if write.isSaved {
            reason = ""
        }
        showsInvalid = false
        write.clear()
    }

    private func note(_ problem: APIProblem?) {
        guard isAdmitted, let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}
