#if DEBUG
import CoreAuth
import CoreNetwork
import Foundation

public enum ManagementReviewSample: Equatable, Sendable {
    case workforce
    case limited
}

public struct ManagementReviewAccount: Sendable {
    let context: SessionContext
    let sample: ManagementReviewSample
    let recordNamespace: UInt8

    public init(context: SessionContext, sample: ManagementReviewSample, recordNamespace: UInt8? = nil) {
        self.context = context
        self.sample = sample
        self.recordNamespace = recordNamespace ?? (sample == .workforce ? 1 : 2)
    }

    var isSynthetic: Bool {
        context.isActive && recordNamespace != 0
            && [context.userID, context.sessionID, context.organizationID, context.personID].allSatisfy {
                $0.hasPrefix("sample-")
            }
    }

    func matches(_ scope: SessionScope) -> Bool {
        scope.userID == context.userID && scope.sessionID == context.sessionID
            && scope.organizationID == context.organizationID && scope.personID == context.personID
    }

    func id(_ index: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, recordNamespace, index))
    }

    var identity: ManagementDashboardIdentity {
        ManagementDashboardIdentity(
            userID: context.userID, organizationID: context.organizationID,
            organizationName: sample == .workforce ? "Sample workforce" : "Sample limited workspace",
            displayName: sample == .workforce ? "Sample management account" : "Sample restricted account"
        )
    }

    var requestRows: [ManagementApproval] {
        guard sample == .workforce else { return [] }
        return [
            approval(
                .leave,
                index: 1,
                title: "Sample annual leave A",
                subtitle: "Sample employee A",
                status: "pending"
            ),
            approval(
                .leave,
                index: 2,
                title: "Sample medical leave B",
                subtitle: "Sample employee B",
                status: "approved"
            ),
            approval(
                .attendance,
                index: 3,
                title: "Sample attendance correction",
                subtitle: "Sample employee C",
                status: "pending"
            ),
        ]
    }

    var peopleRows: [ManagementPerson] {
        guard sample == .workforce else { return [] }
        return [
            person(index: 10, name: "Sample employee A", title: "Sample operations coordinator", status: "active"),
            person(index: 11, name: "Sample employee B", title: "Sample specialist", status: "on_leave"),
            person(index: 12, name: "Sample employee C", title: "Sample former colleague", status: "offboarded"),
        ]
    }

    var taskRows: [ManagementTask] {
        [
            ManagementTask(
                id: id(20), ownerUserID: context.userID, title: "Sample review of workforce records",
                notes: nil, priority: .normal, dueLocalDate: "2027-01-31", done: false
            ),
            ManagementTask(
                id: id(21), ownerUserID: context.userID, title: "Sample completed checklist",
                notes: nil, priority: .low, dueLocalDate: nil, done: true
            ),
        ]
    }

    var grants: ManagementReadGrants {
        if sample == .limited {
            return ManagementReadGrants(
                home: .granted, approvals: .denied, people: .denied, personDetails: .denied, tasks: .granted
            )
        }
        return ManagementReadGrants(
            home: .granted,
            approvals: .granted(ManagementApprovalGrant(
                kinds: [.leave, .attendance], subjects: Set(requestRows.map(\.id))
            )),
            people: .granted(Set(peopleRows.map(\.id))),
            personDetails: .granted(Set(peopleRows.prefix(1).map(\.id))),
            tasks: .granted
        )
    }

    private func approval(
        _ kind: ManagementApprovalKind, index: UInt8, title: String, subtitle: String, status: String
    ) -> ManagementApproval {
        ManagementApproval(
            id: ManagementApprovalKey(kind: kind, recordID: id(index)),
            title: title, subtitle: subtitle, status: status,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(index) * 60)
        )
    }

    private func person(index: UInt8, name: String, title: String, status: String) -> ManagementPerson {
        ManagementPerson(
            id: ManagementPersonSubject(employeeID: id(index), personID: id(index + 30)),
            name: name, jobTitle: title, department: "Sample department",
            branch: nil, status: status, startDate: "2026-01-15"
        )
    }
}

/// Explicit disposable samples only. Every read requires exact supplied synthetic context.
/// No transport, credentials, persistent storage, notifications or mutations.
public struct ManagementReviewFixture: ManagementReadAPIProviding {
    private let accounts: [ManagementReviewAccount]

    public init(accounts: [ManagementReviewAccount]) {
        let valid = accounts.filter(\.isSynthetic)
        // Distinct IDs across fixture workspaces; ambiguity denies both rather than picking one.
        self.accounts = valid.filter { candidate in
            valid.filter { $0.recordNamespace == candidate.recordNamespace }.count == 1
                && valid.filter { $0.context.sessionID == candidate.context.sessionID }.count == 1
        }
    }

    public func grants(for scope: SessionScope) -> ManagementReadGrants? {
        account(for: scope)?.grants
    }

    public func dashboard(scope: SessionScope) async -> ManagementReadResult<ManagementDashboardIdentity> {
        guard let account = account(for: scope) else { return .denied }
        return .success(account.identity)
    }

    public func approvals(
        scope: SessionScope, kind: ManagementApprovalKind
    ) async -> ManagementReadResult<ManagementReadWindow<ManagementApproval>> {
        guard let account = account(for: scope), case let .granted(grant) = account.grants.approvals,
              grant.kinds.contains(kind)
        else { return .denied }
        return .success(ManagementReadWindow(
            rows: account.requestRows.filter { $0.id.kind == kind }, coverage: .receivedOnly
        ))
    }

    public func people(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementPerson>> {
        guard let account = account(for: scope), case .granted = account.grants.people else { return .denied }
        return .success(ManagementReadWindow(rows: account.peopleRows, coverage: .receivedOnly))
    }

    public func person(
        scope: SessionScope, subject: ManagementPersonSubject
    ) async -> ManagementReadResult<ManagementPersonDetail> {
        guard let account = account(for: scope), case let .granted(subjects) = account.grants.personDetails,
              subjects.contains(subject), let person = account.peopleRows.first(where: { $0.id == subject })
        else { return .denied }
        return .success(ManagementPersonDetail(person: person, endDate: nil, managerName: "Sample manager"))
    }

    public func myTasks(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementTask>> {
        guard let account = account(for: scope) else { return .denied }
        return .success(ManagementReadWindow(rows: account.taskRows, coverage: .complete))
    }

    private func account(for scope: SessionScope) -> ManagementReviewAccount? {
        let matches = accounts.filter { $0.matches(scope) }
        return matches.count == 1 ? matches.first : nil
    }
}
#endif
