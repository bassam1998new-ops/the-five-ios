import CoreNetwork
import Foundation
import Observation

/// A new interview, or new times for one. The time is always read in the chosen time zone.
@MainActor
@Observable
final class InterviewFormModel {
    struct Seed: Equatable {
        var applicationID: UUID?
        var candidateName: String?
        var candidateEmail: String?
        var roleTitle: String?
    }

    enum Draft: Equatable, Sendable {
        case create(HiringInterviewDraft)
        case reschedule(HiringInterviewChange)
    }

    static let durations = [30, 45, 60, 90, 120]

    let original: HiringInterview?
    let applicationID: UUID?
    var candidateName: String
    var candidateEmail: String
    var roleTitle: String
    var title = ""
    var kind = HiringInterview.Kind.video
    var startsAt: Date
    var minutes = 60
    var place: String
    var zone = WorkplaceTime.zone {
        didSet { keepClockReading(from: oldValue) }
    }

    private(set) var showsErrors = false
    private(set) var isSaved = false
    /// A new booking: a lost answer is left for the person to look up.
    let creation = OnceWrite()
    /// All entry paths inspect the same original reviewed PATCH, including an unresolved change.
    var update: InterviewIntent? { original.flatMap { owner?.intent($0.id) } }
    @ObservationIgnored private weak var owner: InterviewsModel?

    init(owner: InterviewsModel, seed: Seed) {
        self.owner = owner
        original = nil
        applicationID = seed.applicationID
        candidateName = seed.candidateName ?? ""
        candidateEmail = seed.candidateEmail ?? ""
        roleTitle = seed.roleTitle ?? ""
        startsAt = Self.nextHour()
        place = ""
    }

    init(owner: InterviewsModel, rescheduling interview: HiringInterview) {
        self.owner = owner
        original = interview
        applicationID = interview.applicationID
        candidateName = interview.candidateName ?? ""
        candidateEmail = interview.candidateEmail ?? ""
        roleTitle = interview.roleTitle ?? ""
        kind = interview.kind
        startsAt = interview.startsAt ?? Self.nextHour()
        place = interview.locationOrLink ?? ""
        if let start = interview.startsAt, let end = interview.endsAt, end > start {
            minutes = Int(end.timeIntervalSince(start) / 60)
        }
    }

    private static func nextHour() -> Date {
        let hour = (Date().timeIntervalSince1970 / 3600).rounded(.up) * 3600
        return Date(timeIntervalSince1970: hour + 86400)
    }

    /// The workplace zone, this device's, and the other zones the company's cities use.
    var zones: [TimeZone] {
        let names = ["Asia/Riyadh", "Asia/Dubai", "UTC"]
        var zones = [WorkplaceTime.zone, TimeZone.current] + names.compactMap(TimeZone.init(identifier:))
        var seen: Set<String> = []
        zones = zones.filter { seen.insert($0.identifier).inserted }
        return zones
    }

    /// Changing the zone keeps the hour the person picked.
    private func keepClockReading(from old: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = old
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: startsAt)
        calendar.timeZone = zone
        parts.timeZone = zone
        if let moved = calendar.date(from: parts) {
            startsAt = moved
        }
    }

    var isSending: Bool {
        creation.isSending || update?.isSending == true
    }

    var isLocked: Bool {
        creation.isLocked || update?.isLocked == true
    }

    /// A retained reschedule form must not display old protected dates or places after scope retirement.
    var isRetiredReschedule: Bool { original != nil && owner?.isRetired != false }
    var isRetired: Bool { owner?.isRetired != false }

    /// No second send while the answer is unknown, or once the change is known to be saved.
    var canSave: Bool {
        guard owner?.isRetired == false, !isRetiredReschedule, !isLocked, !isSaved, !creation.savedEarlier else {
            return false
        }
        return original.map { owner?.canReview($0) == true } ?? true
    }

    var errors: [String: String] {
        var errors: [String: String] = [:]
        if original == nil, applicationID == nil, HiringInput.clean(candidateName).isEmpty {
            errors["name"] = "interview.error.name"
        }
        if candidateName.count > 200 || roleTitle.count > 200 || title.count > 200 {
            errors["name"] = "form.error.tooLong"
        }
        let email = HiringInput.clean(candidateEmail)
        if original == nil, !email.isEmpty, !Self.isEmail(email) {
            errors["email"] = "interview.error.email"
        }
        if startsAt <= Date() {
            errors["time"] = "interview.error.past"
        }
        let link = HiringInput.clean(place).lowercased()
        if link.hasPrefix("http://") {
            errors["place"] = "interview.error.secureLink"
        } else if link.count > 500 {
            errors["place"] = "form.error.tooLong"
        }
        return errors
    }

    private static func isEmail(_ text: String) -> Bool {
        text.range(of: #"^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil
    }

    func error(_ field: String) -> String? {
        showsErrors ? errors[field] : nil
    }

    var draft: Draft {
        let end = startsAt.addingTimeInterval(Double(minutes) * 60)
        let location = HiringInput.clean(place)
        if original != nil {
            return .reschedule(.reschedule(startsAt: startsAt, endsAt: end, locationOrLink: location))
        }
        var draft = HiringInterviewDraft(kind: kind, startsAt: startsAt, endsAt: end)
        draft.applicationID = applicationID
        draft.title = HiringInput.clean(title).nilIfEmpty
        draft.candidateName = HiringInput.clean(candidateName).nilIfEmpty
        draft.candidateEmail = HiringInput.clean(candidateEmail).nilIfEmpty
        draft.roleTitle = HiringInput.clean(roleTitle).nilIfEmpty
        draft.locationOrLink = location.nilIfEmpty
        return .create(draft)
    }

    func save() async {
        showsErrors = true
        guard errors.isEmpty, canSave, let owner else { return }
        switch draft {
        case let .create(interview): await create(interview, owner)
        case let .reschedule(change): await reschedule(change, owner)
        }
    }

    private func create(_ draft: HiringInterviewDraft, _ owner: InterviewsModel) async {
        let interview = await creation.runReviewed(owner.context, reload: owner.reload) { key in
            await owner.api.createHiringInterview(owner.scope, key: key, draft)
        }
        if let interview {
            isSaved = true
            await owner.saved(interview.id)
        } else if let problem = creation.problem, problem.removesAccess {
            // The session was told already; only the screen is left to clear.
            await owner.forget(problem)
        }
    }

    private func reschedule(_ change: HiringInterviewChange, _ owner: InterviewsModel) async {
        guard let original else { return }
        isSaved = await owner.change(ApplicationInterviewDraft(original, change: change))
    }

    func retryUpdate() async {
        guard !isRetiredReschedule, let id = original?.id, let owner else { return }
        isSaved = await owner.retry(id)
    }

    func edited() {
        if !creation.isLocked, !creation.savedEarlier {
            creation.clear()
        }
    }
}
