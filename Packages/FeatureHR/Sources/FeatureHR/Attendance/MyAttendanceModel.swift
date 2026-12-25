import CoreNetwork
import Foundation
import Observation

/// A person's own corrections, the form that asks for one, and the month when the server offers it.
@MainActor
@Observable
final class MyAttendanceModel {
    static let daysBack = 60

    let context: HRFeatureContext
    let corrections = LiveLoad<[AttendanceCorrection]>()
    let month = LiveLoad<AttendanceMonth>()
    let dayDetail = LiveLoad<AttendanceDayDetail>()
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

    init(
        context: HRFeatureContext, now: @escaping () -> Date = Date.init, media: any ProofConverting = ProofMedia.phone
    ) {
        self.media = media
        self.context = context
        self.now = now
        let today = WorkplaceTime.day(of: now())
        shownMonth = String(today.prefix(7))
        let noon = WorkplaceTime.noon(of: today) ?? now()
        day = noon
        time = WorkplaceTime.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: noon) ?? noon
        write = SafeWrite { [context] draft, key in
            await context.api.requestCorrection(context.scope, key: key, draft)
        }
    }

    var showsMonth: Bool {
        context.features.contains("attendance")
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
        if let model = proofs[correction] {
            return model
        }
        let model = CorrectionProofModel(context: context, correction: correction, media: media) { [weak self] in
            await self?.loadCorrections()
        }
        proofs[correction] = model
        return model
    }

    func load() async {
        await loadCorrections()
        if showsMonth {
            await loadMonth()
        }
    }

    func loadCorrections() async {
        await note(corrections.load { [context] in await context.api.myCorrections(context.scope) })
    }

    func loadMonth(fresh: Bool = false) async {
        let wanted = shownMonth
        await note(month.load(fresh: fresh) { [context] in
            await context.api.myAttendance(context.scope, month: wanted)
        })
    }

    func moveMonth(_ delta: Int) async {
        guard delta < 0 || canGoForward, let next = WorkplaceTime.noon(of: shownMonth + "-15")
            .flatMap({ WorkplaceTime.calendar.date(byAdding: .month, value: delta, to: $0) })
        else { return }
        shownMonth = String(WorkplaceTime.day(of: next).prefix(7))
        await loadMonth(fresh: true)
    }

    func loadDay(_ key: String) async {
        let fresh = dayDetail.value?.day.day != key
        await note(dayDetail.load(fresh: fresh) { [context] in
            await context.api.myAttendanceDay(context.scope, day: key)
        })
    }

    func send() async {
        guard let request else {
            showsInvalid = true
            return
        }
        showsInvalid = false
        await write.send(request)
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
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}
