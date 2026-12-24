import CoreAuth
import Foundation

/// Current customer Management destinations; pipeline is withheld by the pinned read contract.
public enum HiringWorkToolsSurface: String, CaseIterable, Hashable, Sendable {
    case projects, tasks, calendar, assets, roles, candidates, pipeline

    public var hasSeparateDetail: Bool {
        switch self {
        case .projects, .roles, .candidates: true
        default: false
        }
    }
}

/// Independently admitted subject IDs, not a grant derived from a title or a visible tab.
/// No live factory exists until the typed authority and row/field contracts are approved.
public struct HiringWorkToolsGrant: Equatable, Sendable {
    public let listIDs: Set<UUID>
    public let detailIDs: Set<UUID>
    public let relatedSubjectIDs: Set<UUID>
    public let allowsRelatedSummary: Bool

    public init(
        listIDs: Set<UUID>, detailIDs: Set<UUID>, relatedSubjectIDs: Set<UUID> = [],
        allowsRelatedSummary: Bool = false
    ) {
        self.listIDs = listIDs
        self.detailIDs = detailIDs.intersection(listIDs)
        self.relatedSubjectIDs = relatedSubjectIDs
        self.allowsRelatedSummary = allowsRelatedSummary
    }
}

public enum HiringWorkToolsPermission: Equatable, Sendable {
    case unknown, denied
    case granted(HiringWorkToolsGrant)
}

public struct HiringWorkToolsAccess: Equatable, Sendable {
    public let scope: SessionScope
    public let authorityRevision: UUID
    public let navigationEpoch: UUID
    public let surface: HiringWorkToolsSurface
    public let permission: HiringWorkToolsPermission

    public init(
        scope: SessionScope, authorityRevision: UUID, navigationEpoch: UUID,
        surface: HiringWorkToolsSurface, permission: HiringWorkToolsPermission
    ) {
        self.scope = scope
        self.authorityRevision = authorityRevision
        self.navigationEpoch = navigationEpoch
        self.surface = surface
        self.permission = permission
    }
}

/// Presentation values projected from the pinned schemas. Unknown or custom source values are not guessed.
public enum HiringWorkToolsStatus: String, CaseIterable, Hashable, Sendable {
    case all, open, done, active, onHold, placed, archived, scheduled, cancelled, available, assigned, warm, talentPool
    case unknown

    static func filters(for surface: HiringWorkToolsSurface) -> [Self] {
        switch surface {
        case .projects: [.all, .active, .onHold, .done]
        case .tasks: [.all, .open, .done]
        case .calendar: [.all, .scheduled, .cancelled]
        case .assets: [.all, .available, .assigned]
        case .roles: [.all, .open, .placed, .archived]
        case .candidates: [.all, .active, .warm, .talentPool, .archived]
        case .pipeline: []
        }
    }
}

/// Only non-sensitive fields are in this review projection. No compensation, contact, raw links or employee IDs.
public enum HiringWorkToolsField: String, Hashable, Sendable {
    case starts, due, localTime, ends, priority, notes, kind, code, category, location, department, city
    case seniority, experience, vacancies, skills, deadline, company, source, noticePeriod
    case applications, memberRole, stage, enteredStage

    func permitted(on surface: HiringWorkToolsSurface, detailed: Bool) -> Bool {
        switch surface {
        case .tasks: self == .due || self == .localTime || self == .priority || (detailed && self == .notes)
        case .calendar: [.starts, .ends, .kind].contains(self) || (detailed && self == .location)
        case .projects: [.starts, .due].contains(self) || (detailed && self == .memberRole)
        case .assets: [.code, .category].contains(self) || (detailed && [.location, .notes].contains(self))
        case .roles:
            [.department, .city, .seniority, .priority, .vacancies, .deadline].contains(self)
                || (detailed && [.skills, .experience, .applications].contains(self))
        case .candidates:
            [.company, .city, .experience].contains(self)
                || (detailed && [.skills, .source, .noticePeriod, .stage, .enteredStage].contains(self))
        case .pipeline: false
        }
    }
}

public struct HiringWorkToolsFact: Equatable, Sendable, Identifiable {
    public let field: HiringWorkToolsField
    public let value: String

    public init(_ field: HiringWorkToolsField, _ value: String) {
        self.field = field
        self.value = value
    }

    public var id: HiringWorkToolsField {
        field
    }

    var validValue: Bool {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch field {
        case .applications: return Int(value).map { $0 >= 0 } ?? false
        case .vacancies: return Int(value).map { $0 > 0 } ?? false
        default: return true
        }
    }
}

public struct HiringWorkToolsRecord: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let surface: HiringWorkToolsSurface
    public let title: String
    public let subtitle: String?
    public let status: HiringWorkToolsStatus
    public let additionalStatuses: Set<HiringWorkToolsStatus>
    public let facts: [HiringWorkToolsFact]

    public init(
        id: UUID, surface: HiringWorkToolsSurface, title: String, subtitle: String? = nil,
        status: HiringWorkToolsStatus, additionalStatuses: Set<HiringWorkToolsStatus> = [],
        facts: [HiringWorkToolsFact] = []
    ) {
        self.id = id
        self.surface = surface
        self.title = title
        self.subtitle = subtitle
        self.status = status
        self.additionalStatuses = additionalStatuses
        self.facts = facts
    }

    func isValid(for surface: HiringWorkToolsSurface, detailed: Bool) -> Bool {
        let statuses = Set(HiringWorkToolsStatus.filters(for: surface)).subtracting([.all])
        return self.surface == surface
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (status == .unknown || statuses.contains(status))
            && (additionalStatuses.isEmpty || (
                surface == .candidates && status == .active && additionalStatuses.isSubset(of: [.warm, .talentPool])
            ))
            && Set(facts.map(\.id)).count == facts.count
            && facts.allSatisfy { $0.validValue && $0.field.permitted(on: surface, detailed: detailed) }
    }
}

public enum HiringWorkToolsCoverage: Equatable, Sendable {
    case complete, limited
}

public struct HiringWorkToolsWindow: Equatable, Sendable {
    public let records: [HiringWorkToolsRecord]
    public let coverage: HiringWorkToolsCoverage
    /// Extra selected-row facts only where the existing list schema supplies them and detail is granted.
    public let snapshotDetails: [HiringWorkToolsRecord]

    public init(
        records: [HiringWorkToolsRecord], coverage: HiringWorkToolsCoverage,
        snapshotDetails: [HiringWorkToolsRecord] = []
    ) {
        self.records = records
        self.coverage = coverage
        self.snapshotDetails = snapshotDetails
    }
}

/// Role membership/application associations need their own subject grants, beyond the selected parent.
public struct HiringWorkToolsRelatedRow: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let subjectID: UUID
    public let facts: [HiringWorkToolsFact]

    public init(id: UUID, subjectID: UUID, facts: [HiringWorkToolsFact]) {
        self.id = id
        self.subjectID = subjectID
        self.facts = facts
    }
}

public struct HiringWorkToolsDetail: Equatable, Sendable {
    public let record: HiringWorkToolsRecord
    public let related: [HiringWorkToolsRelatedRow]

    public init(record: HiringWorkToolsRecord, related: [HiringWorkToolsRelatedRow] = []) {
        self.record = record
        self.related = related
    }
}

public enum HiringWorkToolsReadResult<Value: Equatable & Sendable>: Equatable, Sendable {
    case success(Value, access: HiringWorkToolsAccess)
    case denied, unavailable, authenticationRequired
}

public protocol HiringWorkToolsReadProviding: Sendable {
    func list(_ access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsWindow>
    func detail(_ id: UUID, access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsDetail>
}

/// Deliberate release-safe implementation. No endpoint or successful data is invented.
public struct HiringWorkToolsUnavailableReadAPI: HiringWorkToolsReadProviding {
    public init() {}

    public func list(_ access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsWindow> {
        .unavailable
    }

    public func detail(
        _ id: UUID, access: HiringWorkToolsAccess
    ) async -> HiringWorkToolsReadResult<HiringWorkToolsDetail> {
        .unavailable
    }
}
