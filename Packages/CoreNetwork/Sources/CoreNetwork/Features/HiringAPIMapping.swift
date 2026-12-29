import Foundation

enum HiringWire {
    static func amount(_ value: Double?) throws -> Decimal? {
        guard let value else { return nil }
        guard value.isFinite, let amount = Decimal(string: "\(value)") else { throw APIProblem(.unreachable) }
        return amount
    }

    static func number(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    static func text(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

/// The server's list, detail and write answers share these fields under different generated names.
protocol HiringRoleRow {
    var id: String { get }
    var title: String { get }
    var dept: String? { get }
    var city: String? { get }
    var seniority: String? { get }
    var experience: String? { get }
    var priorityText: String { get }
    var statusText: String { get }
    var vacancies: Int { get }
    var salaryMin: Double? { get }
    var salaryMax: Double? { get }
    var skills: [String] { get }
    var deadline: String? { get }
    var openedAt: String { get }
}

extension Components.Schemas.HiringRolesListResponse.dataPayload.rolesPayloadPayload: HiringRoleRow {
    var priorityText: String {
        priority.rawValue
    }

    var statusText: String {
        status.rawValue
    }
}

extension Components.Schemas.HiringRoleDetailResponse.dataPayload.rolePayload: HiringRoleRow {
    var priorityText: String {
        priority.rawValue
    }

    var statusText: String {
        status.rawValue
    }
}

extension Components.Schemas.CreateHiringRoleResponse.dataPayload: HiringRoleRow {
    var priorityText: String {
        priority.rawValue
    }

    var statusText: String {
        status.rawValue
    }
}

extension Components.Schemas.UpdateHiringRoleResponse.dataPayload: HiringRoleRow {
    var priorityText: String {
        priority.rawValue
    }

    var statusText: String {
        status.rawValue
    }
}

extension HiringRole {
    init(_ row: some HiringRoleRow) throws {
        guard let priority = Priority(rawValue: row.priorityText), let status = Status(rawValue: row.statusText)
        else { throw APIProblem(.unreachable) }
        try self.init(
            id: AttendanceWire.id(row.id), title: row.title, department: HiringWire.text(row.dept),
            city: HiringWire.text(row.city), seniority: HiringWire.text(row.seniority),
            experience: HiringWire.text(row.experience), priority: priority, status: status,
            vacancies: row.vacancies, salaryMin: HiringWire.amount(row.salaryMin),
            salaryMax: HiringWire.amount(row.salaryMax), skills: row.skills,
            deadline: DocumentsWire.day(HiringWire.text(row.deadline)),
            openedAt: AttendanceWire.instant(row.openedAt)
        )
    }
}

protocol HiringCandidateRow {
    var id: String { get }
    var name: String { get }
    var title: String? { get }
    var company: String? { get }
    var city: String? { get }
    var exp: String? { get }
    var skills: [String] { get }
    var source: String? { get }
    var email: String? { get }
    var phone: String? { get }
    var currentSalary: Double? { get }
    var expectedSalary: Double? { get }
    var noticePeriod: String? { get }
    var warm: Bool { get }
    var talentPool: Bool { get }
    var archivedAt: String? { get }
    var updatedAt: String { get }
}

extension Components.Schemas.HiringCandidatesListResponse.dataPayload.candidatesPayloadPayload: HiringCandidateRow {}
extension Components.Schemas.HiringCandidateDetailResponse.dataPayload.candidatePayload: HiringCandidateRow {}

extension HiringCandidate {
    init(_ row: some HiringCandidateRow) throws {
        try self.init(
            id: AttendanceWire.id(row.id), name: row.name, title: HiringWire.text(row.title),
            company: HiringWire.text(row.company), city: HiringWire.text(row.city),
            experience: HiringWire.text(row.exp), skills: row.skills, source: HiringWire.text(row.source),
            email: HiringWire.text(row.email), phone: HiringWire.text(row.phone),
            currentSalary: HiringWire.amount(row.currentSalary),
            expectedSalary: HiringWire.amount(row.expectedSalary),
            noticePeriod: HiringWire.text(row.noticePeriod), isWarm: row.warm, isTalentPool: row.talentPool,
            isArchived: row.archivedAt != nil, updatedAt: AttendanceWire.instant(row.updatedAt), stamp: row.updatedAt
        )
    }
}

extension HiringApplication {
    init(_ row: Components.Schemas.HiringCandidateDetailResponse.dataPayload.applicationsPayloadPayload) throws {
        guard ServerDate.instant(row.updatedAt) != nil else { throw APIProblem(.unreachable) }
        try self.init(
            id: AttendanceWire.id(row.id), roleID: AttendanceWire.id(row.roleId), stage: HiringStage(row.stageKey),
            matchScore: HiringWire.amount(row.matchScore), sourceChannel: HiringWire.text(row.sourceChannel),
            enteredStageAt: AttendanceWire.instant(row.enteredStageAt),
            createdAt: AttendanceWire.instant(row.createdAt), isArchived: row.archivedAt != nil,
            stamp: row.updatedAt, canScore: row.canScore
        )
    }
}

protocol HiringInterviewRow {
    var id: String { get }
    var applicationId: String? { get }
    var kind: String { get }
    var status: String { get }
    var title: String? { get }
    var roleTitle: String? { get }
    var candidateName: String? { get }
    var candidateEmail: String? { get }
    var locationOrLink: String? { get }
    var startsAt: String? { get }
    var endsAt: String? { get }
    var archivedAt: String? { get }
    var updatedAt: String { get }
    var canRecordOutcome: Bool { get }
    var canReschedule: Bool { get }
    var canCancel: Bool { get }
}

extension Components.Schemas.HiringInterviewsListResponse.dataPayload.interviewsPayloadPayload: HiringInterviewRow {}
extension Components.Schemas.CreateHiringInterviewResponse.dataPayload: HiringInterviewRow {}
extension Components.Schemas.UpdateHiringInterviewResponse.dataPayload: HiringInterviewRow {}

extension HiringInterview {
    init(_ row: some HiringInterviewRow) throws {
        try self.init(
            id: AttendanceWire.id(row.id), applicationID: row.applicationId.map { try AttendanceWire.id($0) },
            kind: Kind(row.kind), status: Status(row.status), title: HiringWire.text(row.title),
            roleTitle: HiringWire.text(row.roleTitle), candidateName: HiringWire.text(row.candidateName),
            candidateEmail: HiringWire.text(row.candidateEmail),
            locationOrLink: HiringWire.text(row.locationOrLink),
            startsAt: AttendanceWire.instant(ifPresent: row.startsAt),
            endsAt: AttendanceWire.instant(ifPresent: row.endsAt), isArchived: row.archivedAt != nil,
            stamp: row.updatedAt, canRecordOutcome: row.canRecordOutcome, canReschedule: row.canReschedule,
            canCancel: row.canCancel
        )
    }
}

protocol HiringLinkRow {
    var id: String { get }
    var roleId: String { get }
    var label: String { get }
    var labelAr: String { get }
    var channel: String { get }
    var status: String { get }
    var isDefault: Bool { get }
    var archivedAt: String? { get }
    var createdAt: String { get }
}

extension Components.Schemas.HiringLinksListResponse.dataPayload.linksPayloadPayload: HiringLinkRow {}
extension Components.Schemas.CreateHiringLinkResponse.dataPayload: HiringLinkRow {}

extension HiringLink {
    init(_ row: some HiringLinkRow) throws {
        try self.init(
            id: AttendanceWire.id(row.id), roleID: AttendanceWire.id(row.roleId), label: row.label,
            labelArabic: row.labelAr, channel: row.channel, status: row.status, isDefault: row.isDefault,
            isArchived: row.archivedAt != nil, createdAt: AttendanceWire.instant(row.createdAt)
        )
    }
}
