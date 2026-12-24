import CoreAuth
import Foundation

/// Projections consume the generated contract, never an untyped or reconstructed wire format.
/// These remain fixture-tested candidates until independent authority and coverage are verified.
enum ManagementReadProjection {
    static func dashboard(
        _ response: Components.Schemas.HomeResponse, scope: SessionScope
    ) -> ManagementReadResult<ManagementDashboardIdentity> {
        let viewer = response.data.viewer
        guard response.ok, viewer.userId == scope.userID, viewer.orgId == scope.organizationID else {
            return .unavailable
        }
        // Do not project attendance totals, recent activity, pending or unread counts.
        return .success(ManagementDashboardIdentity(
            userID: scope.userID, organizationID: scope.organizationID,
            organizationName: nonBlank(viewer.orgName), displayName: nonBlank(viewer.fullName)
        ))
    }

    static func approvals(
        _ response: Components.Schemas.ApprovalsListResponse, kind: ManagementApprovalKind
    ) -> ManagementReadResult<ManagementReadWindow<ManagementApproval>> {
        guard response.ok else { return .unavailable }
        var rows: [ManagementApproval] = []
        var seen = Set<UUID>()
        for item in response.data.items {
            guard let id = UUID(uuidString: String(describing: item.id)),
                  item.kind.rawValue == kind.rawValue,
                  seen.insert(id).inserted,
                  let title = nonBlank(item.title), let status = nonBlank(item.status),
                  let created = ISO8601DateFormatter().date(from: item.createdAt)
                  ?? fractionalInstant(item.createdAt)
            else { return .unavailable }
            rows.append(ManagementApproval(
                id: ManagementApprovalKey(kind: kind, recordID: id), title: title,
                subtitle: item.subtitle, status: status, createdAt: created
            ))
        }
        // Ignore counts: a bounded list and unsuccessful upstream reads may report zero.
        return .success(ManagementReadWindow(rows: rows, coverage: .receivedOnly))
    }

    static func people(
        _ response: Components.Schemas.PeopleDirectoryResponse
    ) -> ManagementReadResult<ManagementReadWindow<ManagementPerson>> {
        guard response.ok else { return .unavailable }
        var rows: [ManagementPerson] = []
        var employees = Set<UUID>()
        var persons = Set<UUID>()
        for item in response.data.items {
            guard let employee = UUID(uuidString: String(describing: item.id)),
                  let person = UUID(uuidString: String(describing: item.personId)),
                  employees.insert(employee).inserted, persons.insert(person).inserted,
                  let name = nonBlank(item.name), let status = nonBlank(item.status),
                  validOptionalDate(item.startDate)
            else { return .unavailable }
            rows.append(ManagementPerson(
                id: ManagementPersonSubject(employeeID: employee, personID: person), name: name,
                jobTitle: item.title, department: item.department, branch: item.branch,
                status: status, startDate: item.startDate
            ))
        }
        // Neither the old total nor a truncated/empty source proves complete coverage.
        return .success(ManagementReadWindow(rows: rows, coverage: .receivedOnly))
    }

    static func person(
        _ response: Components.Schemas.PersonDetailResponse, subject: ManagementPersonSubject
    ) -> ManagementReadResult<ManagementPersonDetail> {
        let item = response.data
        guard response.ok,
              UUID(uuidString: String(describing: item.id)) == subject.employeeID,
              UUID(uuidString: String(describing: item.personId)) == subject.personID,
              let name = nonBlank(item.name), let status = nonBlank(item.status),
              validOptionalDate(item.startDate), validOptionalDate(item.endDate)
        else { return .unavailable }
        return .success(ManagementPersonDetail(
            person: ManagementPerson(
                id: subject, name: name, jobTitle: item.title, department: item.department,
                branch: item.branch, status: status, startDate: item.startDate
            ),
            endDate: item.endDate, managerName: item.managerName
        ))
    }

    static func tasks(
        _ response: Components.Schemas.TasksListResponse, scope: SessionScope
    ) -> ManagementReadResult<ManagementReadWindow<ManagementTask>> {
        guard response.ok, let actor = UUID(uuidString: scope.userID) else { return .unavailable }
        var rows: [ManagementTask] = []
        var seen = Set<UUID>()
        for item in response.data.tasks {
            guard let id = UUID(uuidString: String(describing: item.id)),
                  UUID(uuidString: String(describing: item.ownerId)) == actor,
                  seen.insert(id).inserted, let title = nonBlank(item.title),
                  let priority = ManagementTaskPriority(rawValue: item.priority.rawValue),
                  validOptionalDate(item.dueLocalDate), validOptionalInstant(item.doneAt)
            else { return .unavailable }
            rows.append(ManagementTask(
                id: id, ownerUserID: scope.userID, title: title, notes: item.notes,
                priority: priority, dueLocalDate: item.dueLocalDate, done: item.doneAt != nil
            ))
        }
        return .success(ManagementReadWindow(rows: rows, coverage: .receivedOnly))
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    private static func fractionalInstant(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value)
    }

    private static func validOptionalInstant(_ value: String?) -> Bool {
        guard let value else { return true }
        return ISO8601DateFormatter().date(from: value) != nil || fractionalInstant(value) != nil
    }

    private static func validOptionalDate(_ value: String?) -> Bool {
        guard let value else { return true }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let parsed = formatter.date(from: value) else { return false }
        return formatter.string(from: parsed) == value
    }
}
