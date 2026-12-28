import CoreAuth
import Foundation

public struct HiringRole: Equatable, Sendable, Identifiable {
    public enum Priority: String, CaseIterable, Sendable {
        case low, medium, high
    }

    public enum Status: String, CaseIterable, Sendable {
        case open
        /// Every opening is filled.
        case placed
        case archived
    }

    public let id: UUID
    public let title: String
    public let department: String?
    public let city: String?
    public let seniority: String?
    public let experience: String?
    public let priority: Priority
    public let status: Status
    public let vacancies: Int
    /// The server names no currency. Nil when the person may not see it or none is set.
    public let salaryMin: Decimal?
    public let salaryMax: Decimal?
    public let skills: [String]
    /// Calendar day, `YYYY-MM-DD`.
    public let deadline: String?
    public let openedAt: Date
}

public struct HiringRoleList: Equatable, Sendable {
    public let roles: [HiringRole]
    /// What the server holds. It can be more than it sent.
    public let total: Int
}

public struct HiringRoleDetail: Equatable, Sendable {
    public let role: HiringRole
    public let applicationCount: Int
}

public struct HiringCandidate: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let title: String?
    public let company: String?
    public let city: String?
    public let experience: String?
    public let skills: [String]
    public let source: String?
    public let email: String?
    public let phone: String?
    public let currentSalary: Decimal?
    public let expectedSalary: Decimal?
    public let noticePeriod: String?
    public let isWarm: Bool
    public let isTalentPool: Bool
    public let isArchived: Bool
    public let updatedAt: Date
    /// Original server revision text, not a re-encoded Date.
    public let stamp: String
}

public struct HiringCandidateList: Equatable, Sendable {
    public let candidates: [HiringCandidate]
    public let total: Int
}

/// The stages the server accepts. A stage it adds later is kept and never offered as a target.
public enum HiringStage: Hashable, Sendable {
    case applied, screen, interview, offer, placed, noAnswer, unqualified, lost
    case other(String)

    /// Every stage a candidate can be moved to, in the order of the work.
    public static let known: [HiringStage] = [
        .applied, .screen, .interview, .offer, .placed, .noAnswer, .unqualified, .lost,
    ]

    public init(_ wire: String) {
        self = Self.known.first { $0.wireValue == wire } ?? .other(wire)
    }

    public var wireValue: String {
        switch self {
        case .applied: "applied"
        case .screen: "screen"
        case .interview: "interview"
        case .offer: "offer"
        case .placed: "placed"
        case .noAnswer: "no_answer"
        case .unqualified: "unqualified"
        case .lost: "lost"
        case let .other(text): text
        }
    }
}

/// One candidate on one role.
public struct HiringApplication: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let roleID: UUID
    public let stage: HiringStage
    public let matchScore: Decimal?
    public let sourceChannel: String?
    public let enteredStageAt: Date
    public let createdAt: Date
    public let isArchived: Bool
    /// Original application's current updatedAt, for exact selected-record reads.
    public let stamp: String
    /// The server's answer. Nothing is offered without it.
    public let canScore: Bool
}

/// What the server says this person may do with one candidate. Nothing is offered without it.
public struct HiringCandidateRights: Equatable, Sendable {
    public let canEdit: Bool
    /// Also restoring one.
    public let canArchive: Bool
    public let canEditPay: Bool

    public init(canEdit: Bool = false, canArchive: Bool = false, canEditPay: Bool = false) {
        self.canEdit = canEdit
        self.canArchive = canArchive
        self.canEditPay = canEditPay
    }
}

public struct HiringCandidateDetail: Equatable, Sendable {
    public let candidate: HiringCandidate
    public let applications: [HiringApplication]
    public let rights: HiringCandidateRights
}

public struct HiringStageMove: Equatable, Sendable {
    public let candidateID: UUID
    public let applicationID: UUID
    public let from: HiringStage
    public let to: HiringStage
    public let reason: String?
    public let notifyCandidate: Bool
    /// Email seen at confirmation, never sent to the stage endpoint.
    public let expectedEmail: String?

    public init(
        candidateID: UUID, applicationID: UUID, from: HiringStage, to: HiringStage, reason: String?,
        notifyCandidate: Bool = false, expectedEmail: String? = nil
    ) {
        self.candidateID = candidateID
        self.applicationID = applicationID
        self.from = from
        self.to = to
        self.reason = reason
        self.notifyCandidate = notifyCandidate
        self.expectedEmail = expectedEmail
    }
}

public struct HiringStageReceipt: Equatable, Sendable {
    public let applicationID: UUID
    public let from: HiringStage
    public let to: HiringStage
}

/// A new role, or the changed fields of one. A nil field is left as it is on the server.
public struct HiringRoleFields: Equatable, Sendable {
    public var title: String?
    public var department: String?
    public var city: String?
    public var seniority: String?
    public var experience: String?
    public var priority: HiringRole.Priority?
    public var vacancies: Int?
    public var salaryMin: Decimal?
    public var salaryMax: Decimal?
    public var skills: [String]?
    public var deadline: String?
    /// Saved values to remove. A nil above only means "not changed".
    public var removed: Set<Removable> = []

    public enum Removable: String, Sendable {
        case salaryMin, salaryMax, deadline
    }

    public init() {}
}

public struct HiringInterview: Equatable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case phone, video, onsite, technical, panel
        case other(String)

        /// The kinds a new interview may have.
        public static let bookable: [Kind] = [.phone, .video, .onsite]
        /// Also the kinds older interviews carry, which the server no longer books.
        static let known: [Kind] = bookable + [.technical, .panel]

        init(_ wire: String) {
            self = Self.known.first { $0.wireValue == wire } ?? .other(wire)
        }

        public var wireValue: String {
            switch self {
            case .phone: "phone"
            case .video: "video"
            case .onsite: "onsite"
            case .technical: "technical"
            case .panel: "panel"
            case let .other(text): text
            }
        }
    }

    public enum Status: Hashable, Sendable {
        case proposed, scheduled, completed, cancelled, noShow
        case other(String)

        public var wireValue: String {
            switch self {
            case .proposed: "proposed"
            case .scheduled: "scheduled"
            case .completed: "completed"
            case .cancelled: "cancelled"
            case .noShow: "no_show"
            case let .other(wire): wire
            }
        }

        init(_ wire: String) {
            switch wire {
            case "proposed": self = .proposed
            case "scheduled": self = .scheduled
            case "completed": self = .completed
            case "cancelled": self = .cancelled
            case "no_show": self = .noShow
            default: self = .other(wire)
            }
        }

        /// Still ahead of an outcome, so it can be changed.
        public var isOpen: Bool {
            self == .proposed || self == .scheduled
        }
    }

    public let id: UUID
    public let applicationID: UUID?
    public let kind: Kind
    public let status: Status
    public let title: String?
    public let roleTitle: String?
    public let candidateName: String?
    public let candidateEmail: String?
    public let locationOrLink: String?
    public let startsAt: Date?
    public let endsAt: Date?
    public let isArchived: Bool
    /// Server revision for a fresh-read review. The interview PATCH does not accept a CAS fence.
    public let stamp: String
    /// The server's answers. Nothing is offered without them.
    public let canRecordOutcome: Bool
    public let canReschedule: Bool
    public let canCancel: Bool

    /// Only a secure web address is ever opened.
    public var meetingLink: URL? {
        guard let text = locationOrLink?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.isEmpty == false
        else { return nil }
        return url
    }
}

public struct HiringInterviewList: Equatable, Sendable {
    public let interviews: [HiringInterview]
    public let total: Int
}

public struct HiringInterviewDraft: Equatable, Sendable {
    public var applicationID: UUID?
    public var title: String?
    public var kind: HiringInterview.Kind
    public var startsAt: Date
    public var endsAt: Date
    public var locationOrLink: String?
    public var roleTitle: String?
    public var candidateName: String?
    public var candidateEmail: String?

    public init(kind: HiringInterview.Kind, startsAt: Date, endsAt: Date) {
        self.kind = kind
        self.startsAt = startsAt
        self.endsAt = endsAt
    }
}

public enum HiringInterviewChange: Equatable, Sendable {
    case reschedule(startsAt: Date, endsAt: Date, locationOrLink: String)
    case cancel
    case completed
    case noShow
}

public struct HiringLink: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let roleID: UUID
    public let label: String
    public let labelArabic: String
    public let channel: String
    public let status: String
    public let isDefault: Bool
    public let isArchived: Bool
    public let createdAt: Date
}

public struct HiringLinkList: Equatable, Sendable {
    public let links: [HiringLink]
    public let total: Int
}

public struct HiringLinkDraft: Equatable, Sendable {
    public let roleID: UUID
    public let label: String
    public let labelArabic: String?
    public let channel: String
    public let isDefault: Bool

    public init(roleID: UUID, label: String, labelArabic: String?, channel: String, isDefault: Bool) {
        self.roleID = roleID
        self.label = label
        self.labelArabic = labelArabic
        self.channel = channel
        self.isDefault = isDefault
    }
}

/// A hiring list the server sends a page at a time.
public protocol HiringList: Equatable, Sendable {
    associatedtype Row: Identifiable, Equatable, Sendable
    var rows: [Row] { get }
    /// What the server holds under the same question.
    var total: Int { get }
    init(rows: [Row], total: Int)
}

extension HiringRoleList: HiringList {
    public var rows: [HiringRole] {
        roles
    }

    public init(rows: [HiringRole], total: Int) {
        self.init(roles: rows, total: total)
    }
}

extension HiringCandidateList: HiringList {
    public var rows: [HiringCandidate] {
        candidates
    }

    public init(rows: [HiringCandidate], total: Int) {
        self.init(candidates: rows, total: total)
    }
}

extension HiringInterviewList: HiringList {
    public var rows: [HiringInterview] {
        interviews
    }

    public init(rows: [HiringInterview], total: Int) {
        self.init(interviews: rows, total: total)
    }
}

extension HiringLinkList: HiringList {
    public var rows: [HiringLink] {
        links
    }

    public init(rows: [HiringLink], total: Int) {
        self.init(links: rows, total: total)
    }
}
